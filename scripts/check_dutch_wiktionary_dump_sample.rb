# frozen_string_literal: true

require 'csv'
require 'json'
require 'zlib'
require 'stringio'

# Checks whether Dutch Wiktionary's machine-readable dump contains Dutch verb
# glosses for representative SlovoKlad verb samples across typologically diverse languages.
module WiktionaryDutchDumpSample
  ROOT = File.expand_path('..', __dir__)
  DATASETS = %w[en fr de es it ru he].freeze
  OUTPUT = ENV.fetch('WIKTIONARY_SAMPLE_OUTPUT', 'tmp/wiktionary-dutch-sample.csv')
  DUMP = ENV.fetch('WIKTIONARY_DUMP', 'tmp/nl-extract.jsonl.gz')
  LIMIT = Integer(ENV.fetch('WIKTIONARY_SAMPLE_LIMIT', '50'))

  def self.normalize(value)
    value.to_s.unicode_normalize(:nfc).downcase.strip
  end

  def self.load_sample
    DATASETS.to_h do |language|
      path = File.join(ROOT, 'data', 'verb_tables', 'initial', "#{language}.json")
      document = JSON.parse(File.read(path, encoding: 'UTF-8'))
      [language, document.fetch('verbs').first(LIMIT).map { |verb| normalize(verb.fetch('infinitive')) }]
    end
  end

  def self.run
    sample = load_sample
    results = {}
    sample.each do |language, lemmas|
      lemmas.each { |lemma| results[[language, lemma]] = { entries: 0, verb_entries: 0, glosses: [] } }
    end

    scanned = 0
    Zlib::GzipReader.open(DUMP) do |gzip|
      gzip.each_line do |line|
        scanned += 1
        record = JSON.parse(line)
        language = record['lang_code'].to_s
        lemma = normalize(record['word'])
        key = [language, lemma]
        next unless results.key?(key)

        result = results[key]
        result[:entries] += 1
        next unless record['pos'] == 'verb'

        result[:verb_entries] += 1
        Array(record['senses']).each do |sense|
          Array(sense['glosses']).each do |gloss|
            value = gloss.to_s.strip
            result[:glosses] << value unless value.empty?
          end
        end
      rescue JSON::ParserError
        next
      end
    end

    FileUtils.mkdir_p(File.dirname(OUTPUT))
    CSV.open(OUTPUT, 'w', write_headers: true,
             headers: %w[source_language lemma matching_entries verb_entries dutch_glosses status]) do |csv|
      results.each do |(language, lemma), result|
        glosses = result[:glosses].uniq
        status = if result[:verb_entries].positive? && glosses.any?
                   'dutch_verb_gloss_found'
                 elsif result[:verb_entries].positive?
                   'verb_entry_without_gloss'
                 elsif result[:entries].positive?
                   'entry_found_but_not_verb'
                 else
                   'not_found'
                 end
        csv << [language, lemma, result[:entries], result[:verb_entries], glosses.join(' | '), status]
      end
    end

    counts = results.values.group_by do |result|
      if result[:verb_entries].positive? && result[:glosses].any?
        'dutch_verb_gloss_found'
      elsif result[:verb_entries].positive?
        'verb_entry_without_gloss'
      elsif result[:entries].positive?
        'entry_found_but_not_verb'
      else
        'not_found'
      end
    end.transform_values(&:length)

    puts '# Dutch Wiktionary dump sample'
    puts
    puts "- Dump: #{DUMP}"
    puts "- JSONL records scanned: #{scanned}"
    puts "- Sample: #{results.length} lemmas (first #{LIMIT} per source language)"
    puts
    puts '| Result | Lemmas |'
    puts '|---|---:|'
    %w[dutch_verb_gloss_found verb_entry_without_gloss entry_found_but_not_verb not_found].each do |status|
      puts "| #{status} | #{counts.fetch(status, 0)} |"
    end
    puts
    puts "- CSV: #{OUTPUT}"
  end
end

require 'fileutils'
WiktionaryDutchDumpSample.run if $PROGRAM_NAME == __FILE__
