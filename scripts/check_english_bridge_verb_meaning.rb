# frozen_string_literal: true

require 'csv'
require 'fileutils'
require 'optparse'
require_relative '../models/google_translate_verb_meaning_lookup'
require_relative 'check_verb_meaning_coverage'

# Compares direct Russian -> target verb candidates with Russian -> English ->
# target candidates. English bridge terms must already be positively confirmed
# as English verbs. Translation and validation results are persisted separately.
module EnglishBridgeVerbMeaningExperiment
  TARGET_LANGUAGES = %w[he fa].freeze
  TRANSLATION_HEADERS = %w[
    source_language target_language source_lemma english_bridge_verbs
    bridge_candidates status error
  ].freeze
  VALIDATION_HEADERS = %w[target_language candidate status error].freeze
  CONFIRMATION_HEADERS = %w[
    source_language target_language source_lemma english_bridge_verbs
    bridge_candidates confirmed_bridge_verbs status error
  ].freeze
  COMPARISON_HEADERS = %w[
    target_language source_entries direct_confirmed bridge_confirmed
    direct_only bridge_only neither direct_percent bridge_percent
  ].freeze

  def self.read_csv(path)
    raise "Required CSV not found: #{path}" unless File.file?(path)

    CSV.foreach(path, headers: true, encoding: 'UTF-8').map(&:to_h)
  end

  def self.write_csv(path, headers, rows)
    FileUtils.mkdir_p(File.dirname(path))
    CSV.open(path, 'w', write_headers: true, headers: headers, encoding: 'UTF-8') do |csv|
      rows.each { |row| csv << headers.map { |header| row[header.to_sym] } }
    end
  end

  def self.validation_key(language, candidate)
    [language, candidate.downcase].join("\0")
  end

  def self.load_validation_state(path)
    return {} unless File.file?(path)

    CSV.foreach(path, headers: true, encoding: 'UTF-8').each_with_object({}) do |row, saved|
      saved[validation_key(row['target_language'], row['candidate'])] = row.to_h
    end
  end

  def self.run(argv)
    options = {
      cache_dir: File.join(Dir.home, '.cache', 'slovoklad', 'verb-meaning-coverage'),
      classification: File.expand_path('../tmp/verb-meaning-coverage/classification.csv', __dir__),
      confirmation: File.expand_path('../tmp/verb-meaning-coverage/verb-confirmation.csv', __dir__),
      translations_output: File.expand_path('../tmp/verb-meaning-coverage/bridge-translations.csv', __dir__),
      confirmation_output: File.expand_path('../tmp/verb-meaning-coverage/bridge-confirmation.csv', __dir__),
      comparison_output: File.expand_path('../tmp/verb-meaning-coverage/bridge-comparison.csv', __dir__)
    }
    OptionParser.new do |parser|
      parser.banner = 'Usage: ruby scripts/check_english_bridge_verb_meaning.rb [options]'
      parser.on('--cache-dir DIR', 'Persistent translation and validation cache') { |value| options[:cache_dir] = value }
      parser.on('--classification FILE', 'Direct-route non-verb classification CSV') { |value| options[:classification] = value }
      parser.on('--confirmation FILE', 'Direct-route positive confirmation CSV') { |value| options[:confirmation] = value }
      parser.on('--translations-output FILE', 'Bridge translation CSV output') { |value| options[:translations_output] = value }
      parser.on('--confirmation-output FILE', 'Bridge verb confirmation CSV output') { |value| options[:confirmation_output] = value }
      parser.on('--comparison-output FILE', 'Direct-versus-bridge comparison CSV output') { |value| options[:comparison_output] = value }
      parser.on('-h', '--help', 'Show this help') do
        puts parser
        return
      end
    end.parse!(argv)

    direct_classification = read_csv(options[:classification])
    direct_confirmation = read_csv(options[:confirmation])
    english_rows = direct_confirmation.select do |row|
      row['source_language'] == 'ru' && row['target_language'] == 'en'
    end

    bridge_requests = english_rows.flat_map do |row|
      next [] unless row['status'] == 'verb_confirmed'

      row['confirmed_verbs'].to_s.split(';').map(&:strip).reject(&:empty?).flat_map do |english_verb|
        TARGET_LANGUAGES.map do |target|
          { language: 'en', lemma: english_verb, target_language: target }
        end
      end
    end.uniq { |request| [request[:lemma].downcase, request[:target_language]] }

    FileUtils.mkdir_p(options[:cache_dir])
    cache_path = File.join(options[:cache_dir], 'translations.json')
    lookup = nil
    lookup = GoogleTranslateVerbMeaningLookup.new(
      cache_path: cache_path,
      validator: VerbMeaningCoverage::DeferredValidator.new,
      fallback_provider: VerbMeaningCoverage::DisabledFallback.new { lookup && lookup.provider_blocked? }
    )

    translation_results = if bridge_requests.empty?
                            []
                          else
                            lookup.lookup_many(bridge_requests, on_progress: lambda do |completed, total|
                              percent = (completed * 100) / total
                              STDOUT.write("\rEnglish bridge translations: #{completed}/#{total} (#{percent}%)")
                              STDOUT.flush
                              STDOUT.write("\n") if completed == total
                            end)
                          end

    translation_details = {}
    bridge_requests.each_with_index do |request, index|
      key = [request[:lemma].downcase, request[:target_language]]
      details = lookup.cached_translation_details(
        language: 'en', lemma: request[:lemma], target_language: request[:target_language]
      )
      result = translation_results[index] || {}
      translation_details[key] = {
        candidates: details ? details[:candidates] : [],
        error: result[:error].to_s,
        retryable: result[:retryable] == true
      }
    end

    translation_rows = []
    bridge_records = []
    english_rows.each do |english_row|
      source_lemma = english_row['source_lemma']
      english_verbs = english_row['status'] == 'verb_confirmed' ?
        english_row['confirmed_verbs'].to_s.split(';').map(&:strip).reject(&:empty?) : []

      TARGET_LANGUAGES.each do |target|
        details = english_verbs.map do |english_verb|
          translation_details[[english_verb.downcase, target]] || { candidates: [], error: '', retryable: false }
        end
        candidates = details.flat_map { |detail| detail[:candidates] }.map(&:strip).reject(&:empty?).uniq
        errors = details.filter_map { |detail| detail[:error] unless detail[:error].empty? }.uniq
        retryable = details.any? { |detail| detail[:retryable] }
        status = if english_verbs.empty?
                   'no_english_bridge'
                 elsif candidates.any?
                   'retrieved'
                 elsif retryable
                   'temporary'
                 else
                   'untranslated'
                 end

        translation_rows << {
          source_language: 'ru', target_language: target, source_lemma: source_lemma,
          english_bridge_verbs: english_verbs.join(';'), bridge_candidates: candidates.join(';'),
          status: status, error: errors.join(' | ')
        }
        bridge_records << {
          source_language: 'ru', target_language: target, source_lemma: source_lemma,
          english_bridge_verbs: english_verbs.join(';'), bridge_candidates: candidates,
          retrieval_status: status, retrieval_error: errors.join(' | ')
        }
      end
    end
    write_csv(options[:translations_output], TRANSLATION_HEADERS, translation_rows)

    state_path = File.join(options[:cache_dir], 'bridge-verb-validation-broad.csv')
    saved = load_validation_state(state_path)
    previous_lemma_results = load_validation_state(File.join(options[:cache_dir], 'bridge-verb-validation.csv'))
    unique_candidates = bridge_records.flat_map do |record|
      record[:bridge_candidates].map { |candidate| [record[:target_language], candidate] }
    end.uniq
    pending = unique_candidates.reject do |language, candidate|
      key = validation_key(language, candidate)
      prior = saved[key]
      prior ||= previous_lemma_results[key] if previous_lemma_results.dig(key, 'status') == 'verb_confirmed'
      prior && prior['status'] != 'temporary'
    end

    validator = WiktionaryVerbLemmaValidator.new
    validation_results = {}
    validation_errors = {}
    pending.group_by(&:first).each do |language, pairs|
      candidates = pairs.map(&:last).uniq
      begin
        validation_results[language] = validator.verb_candidates?(language: language, candidates: candidates)
      rescue LexicalValidationTemporaryError => e
        validation_errors[language] = e.message
      end
    end

    validation_rows = unique_candidates.map do |language, candidate|
      key = validation_key(language, candidate)
      prior = saved[key]
      prior ||= previous_lemma_results[key] if previous_lemma_results.dig(key, 'status') == 'verb_confirmed'
      if prior && prior['status'] != 'temporary'
        prior.transform_keys(&:to_sym)
      else
        confirmed = validation_results.dig(language, candidate) == true
        status = if validation_errors.key?(language)
                   'temporary'
                 elsif confirmed
                   'verb_confirmed'
                 else
                   'no_verb_confirmed'
                 end
        { target_language: language, candidate: candidate, status: status,
          error: validation_errors[language].to_s }
      end
    end
    write_csv(state_path, VALIDATION_HEADERS, validation_rows)
    validation_map = validation_rows.to_h do |row|
      [[row[:target_language], row[:candidate].downcase], row[:status]]
    end

    bridge_confirmation_rows = bridge_records.map do |record|
      confirmed = record[:bridge_candidates].select do |candidate|
        validation_map[[record[:target_language], candidate.downcase]] == 'verb_confirmed'
      end
      has_temporary = record[:bridge_candidates].any? do |candidate|
        validation_map[[record[:target_language], candidate.downcase]] == 'temporary'
      end
      status = if record[:retrieval_status] == 'no_english_bridge'
                 'no_english_bridge'
               elsif confirmed.any?
                 'bridge_verb_confirmed'
               elsif record[:bridge_candidates].empty?
                 record[:retrieval_status] == 'temporary' ? 'temporary' : 'no_translation'
               elsif has_temporary
                 'temporary'
               else
                 'no_verb_confirmed'
               end
      {
        source_language: record[:source_language], target_language: record[:target_language],
        source_lemma: record[:source_lemma], english_bridge_verbs: record[:english_bridge_verbs],
        bridge_candidates: record[:bridge_candidates].join(';'),
        confirmed_bridge_verbs: confirmed.join(';'), status: status,
        error: record[:retrieval_error]
      }
    end
    write_csv(options[:confirmation_output], CONFIRMATION_HEADERS, bridge_confirmation_rows)

    classification_by_source = direct_classification.select do |row|
      row['source_language'] == 'ru' && TARGET_LANGUAGES.include?(row['target_language'])
    end.to_h { |row| [[row['source_lemma'], row['target_language']], row['status']] }
    direct_by_source = direct_confirmation.select do |row|
      row['source_language'] == 'ru' && TARGET_LANGUAGES.include?(row['target_language'])
    end.to_h { |row| [[row['source_lemma'], row['target_language']], row['status']] }
    comparison_rows = TARGET_LANGUAGES.map do |target|
      direct_success = 0
      bridge_success = 0
      direct_only = 0
      bridge_only = 0
      neither = 0
      english_rows.each do |english_row|
        source = english_row['source_lemma']
        direct_ok = classification_by_source[[source, target]] != 'definitely_not_verb' &&
                    direct_by_source[[source, target]] == 'verb_confirmed'
        bridge_ok = bridge_confirmation_rows.any? do |row|
          row[:source_lemma] == source && row[:target_language] == target &&
            row[:status] == 'bridge_verb_confirmed'
        end
        direct_success += 1 if direct_ok
        bridge_success += 1 if bridge_ok
        if direct_ok && !bridge_ok
          direct_only += 1
        elsif bridge_ok && !direct_ok
          bridge_only += 1
        elsif !direct_ok && !bridge_ok
          neither += 1
        end
      end
      total = english_rows.length
      {
        target_language: target, source_entries: total, direct_confirmed: direct_success,
        bridge_confirmed: bridge_success, direct_only: direct_only, bridge_only: bridge_only,
        neither: neither, direct_percent: format('%.1f', total.zero? ? 0 : direct_success * 100.0 / total),
        bridge_percent: format('%.1f', total.zero? ? 0 : bridge_success * 100.0 / total)
      }
    end
    write_csv(options[:comparison_output], COMPARISON_HEADERS, comparison_rows)

    puts '# English bridge experiment: Russian → English → target'
    puts
    puts "- Source entries: #{english_rows.length}"
    puts "- Entries with a confirmed English bridge verb: #{english_rows.count { |row| row['status'] == 'verb_confirmed' }}"
    puts '- Target languages: Hebrew (he), Persian (fa)'
    puts '- Translation cache: shared persistent translations.json'
    puts '- Translation fallback: disabled; no MyMemory requests'
    puts
    puts '| Target | Entries | Direct confirmed | Via English confirmed | Direct % | Via English % | Bridge-only gains |'
    puts '|---|---:|---:|---:|---:|---:|---:|'
    comparison_rows.each do |row|
      puts "| #{row[:target_language]} | #{row[:source_entries]} | #{row[:direct_confirmed]} | #{row[:bridge_confirmed]} | #{row[:direct_percent]}% | #{row[:bridge_percent]}% | #{row[:bridge_only]} |"
    end
    puts
    puts "- Translation CSV: #{options[:translations_output]}"
    puts "- Confirmation CSV: #{options[:confirmation_output]}"
    puts "- Comparison CSV: #{options[:comparison_output]}"
    puts '- Previously retrieved translations and confirmed classifications are reused.'
    puts '- The bridge experiment does not validate semantic equivalence; it measures target-language verb classification only.'
  end
end

EnglishBridgeVerbMeaningExperiment.run(ARGV) if $PROGRAM_NAME == __FILE__
