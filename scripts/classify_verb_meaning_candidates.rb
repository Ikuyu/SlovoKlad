# frozen_string_literal: true

require 'csv'
require 'fileutils'
require 'optparse'
require_relative '../models/google_translate_verb_meaning_lookup'
require_relative '../models/composite_verb_lemma_validator'
require_relative 'check_verb_meaning_coverage'

# Conservatively identifies cached candidates that Wiktionary explicitly
# documents as non-verbs in the requested target language. No translation
# provider or fallback is invoked by this script.
module VerbMeaningCandidateClassification
  HEADERS = %w[
    source_language target_language source_lemma candidate alternatives
    non_verb_alternatives status error
  ].freeze

  def self.row_key(source_language, target_language, source_lemma)
    [source_language, target_language, source_lemma].join("\\0")
  end

  def self.load_saved_rows(path)
    return {} unless File.file?(path)

    CSV.foreach(path, headers: true, encoding: 'UTF-8').each_with_object({}) do |row, saved|
      saved[row_key(row['source_language'], row['target_language'], row['source_lemma'])] = row.to_h
    end
  end

  def self.write_rows(path, rows)
    FileUtils.mkdir_p(File.dirname(path))
    CSV.open(path, 'w', write_headers: true, headers: HEADERS, encoding: 'UTF-8') do |csv|
      rows.each { |row| csv << HEADERS.map { |header| row[header.to_sym] } }
    end
  end

  def self.run(argv)
    options = {
      data_dir: File.expand_path('../data/verb_tables/initial', __dir__),
      cache_dir: File.join(Dir.home, '.cache', 'slovoklad', 'verb-meaning-coverage'),
      output: File.expand_path('../tmp/verb-meaning-coverage/classification.csv', __dir__)
    }
    OptionParser.new do |parser|
      parser.banner = 'Usage: ruby scripts/classify_verb_meaning_candidates.rb [options]'
      parser.on('--data-dir DIR', 'Initial verb dataset directory') { |value| options[:data_dir] = value }
      parser.on('--cache-dir DIR', 'Persistent first-step translation cache') { |value| options[:cache_dir] = value }
      parser.on('--output FILE', 'Classification CSV output path') { |value| options[:output] = value }
      parser.on('-h', '--help', 'Show this help') do
        puts parser
        return
      end
    end.parse!(argv)

    pairs = VerbMeaningCoverage::DEFAULT_PAIRS.map { |pair| pair.split(':', 2) }
    datasets = VerbMeaningCoverage.load_datasets(pairs, options[:data_dir])
    requests = pairs.flat_map do |source, target|
      datasets.fetch(source).map do |lemma|
        { language: source, lemma: lemma, target_language: target }
      end
    end

    cache = GoogleTranslateVerbMeaningLookup.new(
      cache_path: File.join(options[:cache_dir], 'translations.json'),
      validator: Object.new
    )
    puts '# Classify cached translation candidates'
    puts
    puts "- Initial entries: #{requests.length}"
    puts "- Persistent cache: #{File.join(options[:cache_dir], 'translations.json')}"
    puts '- Translation providers: disabled (cache read only)'
    puts

    records = requests.map do |request|
      details = cache.cached_translation_details(
        language: request[:language],
        lemma: request[:lemma],
        target_language: request[:target_language]
      )
      {
        request: request,
        candidate: details && details[:candidate].to_s,
        alternatives: details ? Array(details[:candidates]).map(&:to_s).map(&:strip).reject(&:empty?).uniq : []
      }
    end

    state_path = File.join(options[:cache_dir], 'candidate-classification.csv')
    saved_rows = load_saved_rows(state_path)
    pending_records = records.reject do |record|
      request = record[:request]
      saved = saved_rows[row_key(request[:language], request[:target_language], request[:lemma])]
      saved && saved['status'] != 'temporary'
    end

    validator = WiktionaryVerbLemmaValidator.new
    validation_by_target = {}
    errors_by_target = {}
    pending_records.group_by { |record| record[:request][:target_language] }.each do |target, group|
      candidates = group.flat_map { |record| record[:alternatives] }.uniq
      next if candidates.empty?

      begin
        validation_by_target[target] = validator.definitely_non_verb_lemmas?(
          language: target,
          candidates: candidates
        )
      rescue LexicalValidationTemporaryError => e
        errors_by_target[target] = e.message
      end
    end

    rows = records.map do |record|
      request = record[:request]
      key = row_key(request[:language], request[:target_language], request[:lemma])
      saved = saved_rows[key]
      if saved && saved['status'] != 'temporary'
        next HEADERS.to_h { |header| [header.to_sym, saved[header]] }
      end

      alternatives = record[:alternatives]
      target = request[:target_language]
      non_verbs = alternatives.select { |candidate| validation_by_target.dig(target, candidate) == true }
      status = if alternatives.empty?
                 'cache_missing'
               elsif errors_by_target.key?(target)
                 'temporary'
               elsif non_verbs.length == alternatives.length
                 'definitely_not_verb'
               else
                 'not_proven_non_verb'
               end
      {
        source_language: request[:language],
        target_language: target,
        source_lemma: request[:lemma],
        candidate: record[:candidate].to_s,
        alternatives: alternatives.join(';'),
        non_verb_alternatives: non_verbs.join(';'),
        status: status,
        error: errors_by_target[target].to_s
      }
    end

    FileUtils.mkdir_p(options[:cache_dir])
    write_rows(state_path, rows)
    write_rows(options[:output], rows)

    counts = rows.group_by { |row| row[:status] }.transform_values(&:length)
    puts '## Classification results'
    puts
    puts '| Result | Entries |'
    puts '|---|---:|'
    puts "| Explicitly non-verbal | #{counts.fetch('definitely_not_verb', 0)} |"
    puts "| Not proven non-verbal (includes possible verbs) | #{counts.fetch('not_proven_non_verb', 0)} |"
    puts "| Cache entry missing | #{counts.fetch('cache_missing', 0)} |"
    puts "| Temporary dictionary/network error | #{counts.fetch('temporary', 0)} |"
    puts
    puts "- CSV: #{options[:output]}"
    puts '- Only explicit same-language non-verb evidence is counted as definitely non-verbal.'
    puts '- Unconfirmed candidates are not treated as non-verbs.'
    puts '- No Google Translate or MyMemory requests were made.'
  end
end

VerbMeaningCandidateClassification.run(ARGV) if $PROGRAM_NAME == __FILE__
