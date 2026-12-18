# frozen_string_literal: true

require 'csv'
require 'fileutils'
require 'optparse'
require 'time'
require_relative '../models/google_translate_verb_meaning_lookup'

# Measures verb-translation coverage in two stages:
# 1. Google only, to identify entries without a confirmed verbal meaning.
# 2. Retry only those entries with the normal Google + MyMemory pipeline.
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
      cache_dir: File.expand_path('../tmp/verb-meaning-coverage/cache', __dir__),
      pairs: DEFAULT_PAIRS
    }
    OptionParser.new do |parser|
      parser.banner = 'Usage: ruby scripts/check_verb_meaning_coverage.rb [options]'
      parser.on('--pairs PAIRS', 'Comma-separated source:target pairs') do |value|
        options[:pairs] = value.split(',').map(&:strip).reject(&:empty?)
      end
      parser.on('--data-dir DIR', 'Initial verb dataset directory') { |value| options[:data_dir] = value }
      parser.on('--output FILE', 'CSV output path') { |value| options[:output] = value }
      parser.on('--cache-dir DIR', 'Isolated cache directory') { |value| options[:cache_dir] = value }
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

    # Start with independent, empty caches so previous runs cannot bias coverage.
    FileUtils.rm_rf(options[:cache_dir])
    FileUtils.mkdir_p(options[:cache_dir])
    initial_lookup = nil
    disabled_fallback = DisabledFallback.new { initial_lookup && initial_lookup.provider_blocked? }
    initial_lookup = GoogleTranslateVerbMeaningLookup.new(
      cache_path: File.join(options[:cache_dir], 'initial-google-only.json'),
      fallback_provider: disabled_fallback
    )
    puts '# Verb translation coverage'
    puts
    puts "- Started: #{Time.now.utc.iso8601}"
    puts "- Language pairs: #{pairs.map { |source, target| "#{source} → #{target}" }.join(', ')}"
    puts "- Initial entries: #{requests.length}"
    puts
    puts '## First attempt: Google Translate + target-language verb validation'
    initial_results = lookup_with_progress(initial_lookup, requests, 'Initial')
    initial_rows = rows_for('initial', requests, initial_results)

    retry_indexes = initial_results.each_index.reject do |index|
      initial_results[index] && !initial_results[index][:meaning].to_s.strip.empty?
    end
    retry_requests = retry_indexes.map { |index| requests[index] }

    puts
    puts '## Second attempt: retry initial misses with Google + MyMemory'
    puts "- Entries retried: #{retry_requests.length}"
    retry_lookup = GoogleTranslateVerbMeaningLookup.new(
      cache_path: File.join(options[:cache_dir], 'retry-google.json')
    )
    retry_results = lookup_with_progress(retry_lookup, retry_requests, 'Retry')
    retry_rows = rows_for('retry', retry_requests, retry_results)

    write_csv(options[:output], initial_rows + retry_rows)
    print_summary(pairs, requests, initial_results, retry_results, options[:output])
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
      meaning = result[:meaning].to_s.strip
      retryable = result[:retryable] == true
      status = if !meaning.empty?
                 'success'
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
        candidate: result[:candidate].to_s,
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

  def self.print_summary(pairs, requests, initial_results, retry_results, output)
    initial_successes = initial_results.count { |result| result && !result[:meaning].to_s.strip.empty? }
    retry_indexes = initial_results.each_index.select do |index|
      !initial_results[index] || initial_results[index][:meaning].to_s.strip.empty?
    end
    retry_successes = retry_results.count { |result| result && !result[:meaning].to_s.strip.empty? }
    final_results = initial_results.dup
    retry_indexes.each_with_index { |original_index, retry_index| final_results[original_index] = retry_results[retry_index] }
    final_successes = final_results.count { |result| result && !result[:meaning].to_s.strip.empty? }
    temporary = final_results.count { |result| result && result[:retryable] == true && result[:meaning].to_s.strip.empty? }
    untranslated = final_results.length - final_successes - temporary
    percentage = requests.empty? ? 0.0 : (final_successes * 100.0 / requests.length)

    puts
    puts '## Results'
    puts
    puts '| Metric | Count |'
    puts '|---|---:|'
    puts "| Initial confirmed translations | #{initial_successes} |"
    puts "| Additional translations on retry | #{retry_successes} |"
    puts "| Final confirmed translations | #{final_successes}/#{requests.length} (#{format('%.1f', percentage)}%) |"
    puts "| Temporarily unavailable / inconclusive | #{temporary} |"
    puts "| Still without a confirmed verbal translation | #{untranslated} |"
    puts
    puts '### By language pair'
    puts
    puts '| Pair | Entries | Initially confirmed | Added on retry | Final confirmed |'
    puts '|---|---:|---:|---:|---:|'
    pairs.each do |source, target|
      indexes = requests.each_index.select do |index|
        requests[index][:language] == source && requests[index][:target_language] == target
      end
      first = indexes.count { |index| first_success?(initial_results[index]) }
      added = indexes.count do |index|
        next false if first_success?(initial_results[index])

        retry_index = retry_indexes.index(index)
        retry_index && first_success?(retry_results[retry_index])
      end
      puts "| #{source} → #{target} | #{indexes.length} | #{first} | #{added} | #{first + added} |"
    end
    puts
    puts "- CSV: #{output}"
    puts '- Success means the shared target-language validator confirmed a verbal lemma or verbal expression; temporary errors are reported separately.'
    puts '- The retry phase processes only entries without a confirmed result in the first phase.'
  end

  def self.first_success?(result)
    result && !result[:meaning].to_s.strip.empty?
  end
end

VerbMeaningCoverage.run(ARGV) if $PROGRAM_NAME == __FILE__
