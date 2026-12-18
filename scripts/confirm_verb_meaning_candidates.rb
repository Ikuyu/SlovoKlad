# frozen_string_literal: true

require 'csv'
require 'fileutils'
require 'optparse'
require_relative '../models/composite_verb_lemma_validator'

# Positively confirms cached translation candidates as target-language verb
# lemmas or grammatical verbal expressions. Never calls a translation API.
module VerbMeaningCandidateConfirmation
  HEADERS = %w[
    source_language target_language source_lemma confirmed_verbs
    checked_candidates status error
  ].freeze

  def self.row_key(source_language, target_language, source_lemma)
    [source_language, target_language, source_lemma].join("\\0")
  end

  def self.load_rows(path)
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
      cache_dir: File.join(Dir.home, '.cache', 'slovoklad', 'verb-meaning-coverage'),
      classification: File.expand_path('../tmp/verb-meaning-coverage/classification.csv', __dir__),
      output: File.expand_path('../tmp/verb-meaning-coverage/verb-confirmation.csv', __dir__)
    }
    OptionParser.new do |parser|
      parser.banner = 'Usage: ruby scripts/confirm_verb_meaning_candidates.rb [options]'
      parser.on('--cache-dir DIR', 'Persistent classification cache directory') { |value| options[:cache_dir] = value }
      parser.on('--classification FILE', 'Non-verb classification CSV') { |value| options[:classification] = value }
      parser.on('--output FILE', 'Verb confirmation CSV output path') { |value| options[:output] = value }
      parser.on('-h', '--help', 'Show this help') do
        puts parser
        return
      end
    end.parse!(argv)

    unless File.file?(options[:classification])
      raise "Classification file not found: #{options[:classification]}"
    end

    records = CSV.foreach(options[:classification], headers: true, encoding: 'UTF-8').map(&:to_h)
    state_path = File.join(options[:cache_dir], 'candidate-verb-validation-broad.csv')
    saved = load_rows(state_path)
    previous_lemma_results = load_rows(File.join(options[:cache_dir], 'candidate-verb-validation.csv'))
    pending = records.reject do |record|
      next true if record['status'] == 'definitely_not_verb' || record['status'] == 'cache_missing'

      key = row_key(record['source_language'], record['target_language'], record['source_lemma'])
      prior = saved[key]
      prior ||= previous_lemma_results[key] if previous_lemma_results.dig(key, 'status') == 'verb_confirmed'
      prior && prior['status'] != 'temporary'
    end

    validator = WiktionaryVerbLemmaValidator.new
    results = {}
    errors = {}
    pending.group_by { |record| record['target_language'] }.each do |target, group|
      candidates = group.flat_map do |record|
        non_verbs = record['non_verb_alternatives'].to_s.split(';').map(&:strip)
        record['alternatives'].to_s.split(';').map(&:strip).reject(&:empty?).reject do |candidate|
          non_verbs.include?(candidate)
        end
      end.uniq
      next if candidates.empty?

      begin
        results[target] = validator.verb_candidates?(language: target, candidates: candidates)
      rescue LexicalValidationTemporaryError => e
        errors[target] = e.message
      end
    end

    rows = records.map do |record|
      key = row_key(record['source_language'], record['target_language'], record['source_lemma'])
      if record['status'] == 'definitely_not_verb' || record['status'] == 'cache_missing'
        next HEADERS.to_h { |header| [header.to_sym, header == 'status' ? record['status'] : ''] }
      end

      prior = saved[key]
      prior ||= previous_lemma_results[key] if previous_lemma_results.dig(key, 'status') == 'verb_confirmed'
      next HEADERS.to_h { |header| [header.to_sym, prior[header]] } if prior && prior['status'] != 'temporary'

      target = record['target_language']
      non_verbs = record['non_verb_alternatives'].to_s.split(';').map(&:strip)
      candidates = record['alternatives'].to_s.split(';').map(&:strip).reject(&:empty?).reject do |candidate|
        non_verbs.include?(candidate)
      end
      confirmed = candidates.select { |candidate| results.dig(target, candidate) == true }
      status = if candidates.empty?
                 'no_verb_candidate'
               elsif errors.key?(target)
                 'temporary'
               elsif confirmed.any?
                 'verb_confirmed'
               else
                 'no_verb_confirmed'
               end
      {
        source_language: record['source_language'],
        target_language: target,
        source_lemma: record['source_lemma'],
        confirmed_verbs: confirmed.join(';'),
        checked_candidates: candidates.join(';'),
        status: status,
        error: errors[target].to_s
      }
    end

    write_rows(state_path, rows)
    write_rows(options[:output], rows)
    counts = rows.group_by { |row| row[:status] }.transform_values(&:length)

    puts '# Positive verb-candidate confirmation'
    puts
    puts "- Input candidates: #{records.length}"
    puts "- Translation providers: disabled (cached candidates only)"
    puts "- Persistent result: #{state_path}"
    puts
    puts '| Result | Source entries |'
    puts '|---|---:|'
    puts "| Confirmed verb translation | #{counts.fetch('verb_confirmed', 0)} |"
    puts "| No verb confirmed | #{counts.fetch('no_verb_confirmed', 0)} |"
    puts "| No candidate left to check | #{counts.fetch('no_verb_candidate', 0)} |"
    puts "| Explicitly non-verbal | #{counts.fetch('definitely_not_verb', 0)} |"
    puts "| Temporary dictionary/network error | #{counts.fetch('temporary', 0)} |"
    puts
    puts "- CSV: #{options[:output]}"
    puts '- A candidate is confirmed only with positive target-language verb evidence.'
    puts '- No Google Translate or MyMemory requests were made.'
  end
end

VerbMeaningCandidateConfirmation.run(ARGV) if $PROGRAM_NAME == __FILE__
