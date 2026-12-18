# frozen_string_literal: true

require 'csv'
require 'fileutils'
require 'optparse'
require 'time'
require_relative '../models/google_translate_verb_meaning_lookup'

# Measures first-step translation retrieval without lexical validation or fallback.
# Every provider result is persisted so later stages can reuse it without retranslation.
module VerbMeaningCoverage
  DEFAULT_PAIRS = %w[
    ru:nl ru:en ru:de ru:fr ru:es ru:he ru:sv ru:fa
    en:nl de:nl fr:nl he:nl
  ].freeze
  SPINNER = %w[⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏].freeze
  CSV_HEADERS = %w[
    attempt source_language target_language source_lemma candidate meaning
    provider source_ids status retryable error
  ].freeze

  class DeferredValidator
    def resolve_verb_lemmas(language:, candidates:)
      LexicalValidationPartialResult.new(
        {},
        retryable_error: 'Lexical validation deferred; this first step measures translation retrieval only.'
      )
    end
  end

  class DisabledFallback
    def initialize(&provider_blocked)
      @provider_blocked = provider_blocked
    end

    def translate_only(language:, lemma:, target_language:)
      {
        error: 'MyMemory disabled for the initial Google-only measurement.',
        retryable: @provider_blocked && @provider_blocked.call == true
      }
    end
  end

  def self.run(argv)
    options = {
      data_dir: File.expand_path('../data/verb_tables/initial', __dir__),
      output: File.expand_path('../tmp/verb-meaning-coverage/coverage.csv', __dir__),
      cache_dir: File.join(Dir.home, '.cache', 'slovoklad', 'verb-meaning-coverage'),
      pairs: DEFAULT_PAIRS
    }
    OptionParser.new do |parser|
      parser.banner = 'Usage: ruby scripts/check_verb_meaning_coverage.rb [options]'
      parser.on('--pairs PAIRS', 'Comma-separated source:target pairs') do |value|
        options[:pairs] = value.split(',').map(&:strip).reject(&:empty?)
      end
      parser.on('--data-dir DIR', 'Initial verb dataset directory') { |value| options[:data_dir] = value }
      parser.on('--output FILE', 'CSV output path') { |value| options[:output] = value }
      parser.on('--cache-dir DIR', 'Persistent translation cache directory') { |value| options[:cache_dir] = value }
      parser.on('-h', '--help', 'Show this help') do
        puts parser
        return
      end
    end.parse!(argv)

    pairs = normalize_pairs(options[:pairs])
    datasets = load_datasets(pairs, options[:data_dir])
    requests = []
    pairs.each do |source, target|
      datasets.fetch(source).each do |lemma|
        requests << { language: source, lemma: lemma, target_language: target }
      end
    end

    # Keep one persistent cache for both this first step and later stages.
    # Never clear it: fetched translations and their dictionary alternatives
    # must be reused by subsequent runs.
    FileUtils.mkdir_p(options[:cache_dir])
    cache_path = File.join(options[:cache_dir], 'translations.json')
    initial_lookup = nil
    disabled_fallback = DisabledFallback.new { initial_lookup && initial_lookup.provider_blocked? }
    initial_lookup = GoogleTranslateVerbMeaningLookup.new(
      cache_path: cache_path,
      validator: DeferredValidator.new,
      fallback_provider: disabled_fallback
    )
    puts '# First-step verb translation retrieval'
    puts
    puts "- Started: #{Time.now.utc.iso8601}"
    puts "- Language pairs: #{pairs.map { |source, target| "#{source} → #{target}" }.join(', ')}"
    puts "- Initial entries: #{requests.length}"
    puts "- Persistent cache: #{cache_path}"
    puts
    puts '## First translation step: Google Translate'
    results = lookup_with_progress(initial_lookup, requests, 'Translate')
    rows = rows_for('initial', requests, results)
    write_csv(options[:output], rows)
    print_summary(pairs, requests, results, options[:output])

  end

  def self.normalize_pairs(values)
    pairs = Array(values).map do |value|
      source, target = value.to_s.downcase.split(':', 2)
      unless source&.match?(/\A[a-z]{2,3}\z/) && target&.match?(/\A[a-z]{2,3}\z/) && source != target
        raise ArgumentError, "Invalid language pair #{value.inspect}; expected distinct ISO codes such as ru:nl."
      end
      [source, target]
    end
    raise ArgumentError, 'At least one language pair is required.' if pairs.empty?
    raise ArgumentError, 'Duplicate language pairs are not allowed.' unless pairs.uniq.length == pairs.length

    pairs
  end

  def self.load_datasets(pairs, data_dir)
    pairs.map(&:first).uniq.to_h do |language|
      path = File.join(data_dir, "#{language}.json")
      raise ArgumentError, "No initial verb dataset for source language #{language}: #{path}" unless File.file?(path)

      document = JSON.parse(File.read(path, encoding: 'UTF-8'))
      unless document.is_a?(Hash) && document['schema_version'] == 1 &&
             document['language'].to_s.downcase == language && document['verbs'].is_a?(Array)
        raise ArgumentError, "Invalid initial verb dataset for source language #{language}."
      end
      lemmas = document['verbs'].filter_map do |verb|
        lemma = verb.is_a?(Hash) ? verb['infinitive'].to_s.strip : ''
        lemma unless lemma.empty?
      end
      raise ArgumentError, "Initial verb dataset for #{language} contains no infinitives." if lemmas.empty?

      [language, lemmas]
    end
  end

  def self.lookup_with_progress(lookup, requests, label)
    return [] if requests.empty?

    last_percent = -1
    lookup.lookup_many(requests, on_progress: lambda do |completed, total|
      percent = (completed * 100) / total
      next if percent == last_percent && completed != total

      last_percent = percent
      spinner = SPINNER[completed % SPINNER.length]
      STDOUT.write("\r#{spinner} #{label}: #{completed}/#{total} (#{percent}%)")
      STDOUT.flush
      STDOUT.write("\n") if completed == total
    end)
  end

  def self.rows_for(attempt, requests, results)
    requests.each_with_index.map do |request, index|
      result = results[index] || {}
      candidate = result[:candidate].to_s.strip
      meaning = result[:meaning].to_s.strip
      retryable = result[:retryable] == true
      status = if !candidate.empty?
                 'retrieved'
               elsif retryable
                 'temporary'
               else
                 'untranslated'
               end
      source_ids = Array(result[:source_ids])
      {
        attempt: attempt,
        source_language: request[:language],
        target_language: request[:target_language],
        source_lemma: request[:lemma],
        candidate: candidate,
        meaning: meaning,
        provider: source_ids.first.to_s,
        source_ids: source_ids.join(';'),
        status: status,
        retryable: retryable,
        error: result[:error].to_s
      }
    end
  end

  def self.write_csv(path, rows)
    FileUtils.mkdir_p(File.dirname(path))
    CSV.open(path, 'w', write_headers: true, headers: CSV_HEADERS, encoding: 'UTF-8') do |csv|
      rows.each { |row| csv << CSV_HEADERS.map { |header| row[header.to_sym] } }
    end
  end

  def self.print_summary(pairs, requests, results, output)
    retrieved = results.count { |result| result && !result[:candidate].to_s.strip.empty? }
    temporary = results.count do |result|
      result && result[:candidate].to_s.strip.empty? && result[:retryable] == true
    end
    untranslated = results.length - retrieved - temporary
    no_translation = results.length - retrieved

    puts
    puts '## First-step results'
    puts
    puts '| Metric | Count |'
    puts '|---|---:|'
    puts "| Words offered to Google Translate | #{requests.length} |"
    puts "| Translation candidate retrieved | #{retrieved} |"
    puts "| No translation candidate retrieved | #{no_translation} |"
    puts "|   - Temporary provider/network failure | #{temporary} |"
    puts "|   - No result without a temporary error | #{untranslated} |"
    puts
    puts '### By language pair'
    puts
    puts '| Pair | Entries | Candidate retrieved | No candidate retrieved |'
    puts '|---|---:|---:|---:|'
    pairs.each do |source, target|
      indexes = requests.each_index.select do |index|
        requests[index][:language] == source && requests[index][:target_language] == target
      end
      found = indexes.count do |index|
        results[index] && !results[index][:candidate].to_s.strip.empty?
      end
      puts "| #{source} → #{target} | #{indexes.length} | #{found} | #{indexes.length - found} |"
    end
    puts
    puts "- CSV: #{output}"
    puts '- This is a provider-retrieval count, not a lexical confirmation of verb quality.'
    puts '- All Google translations and dictionary alternatives are retained in the persistent cache for later stages.'
    puts '- Existing cached translations are reused; only cache misses are sent to Google Translate.'
  end
end

VerbMeaningCoverage.run(ARGV) if $PROGRAM_NAME == __FILE__
