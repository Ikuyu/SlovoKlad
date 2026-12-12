#!/usr/bin/env ruby
# frozen_string_literal: true

require 'csv'
require 'json'
require 'fileutils'
require_relative '../models/wiktionary_meaning_fetcher'

ROOT = File.expand_path('..', __dir__)
DATA_DIR = File.join(ROOT, 'data', 'verb_tables', 'initial')
TARGET = ENV.fetch('MEANING_LANGUAGE', 'nl').downcase

datasets = Dir.glob(File.join(DATA_DIR, '*.json')).sort.filter_map do |path|
  data = JSON.parse(File.read(path))
  next if %w[en de].include?(data['language'].to_s.downcase)

  [data['language'].to_s.downcase, Array(data['verbs'])]
end

fetcher = WiktionaryMeaningFetcher.new
rows = []

datasets.each do |language, verbs|
  infinitives = verbs.map { |verb| verb.fetch('infinitive') }
  meanings = fetcher.fetch_many(infinitives, word_language: language, meaning_language: TARGET)

  verbs.each do |verb|
    word = verb.fetch('infinitive')
    meaning = meanings[ word.to_s.unicode_normalize(:nfc).strip.downcase ]
    rows << {
      language: language,
      infinitive: word,
      meaning: meaning.to_s,
      status: meaning ? 'translated_verb' : 'not_found_or_not_verified'
    }
  end
end

out_dir = File.join(ROOT, 'tmp', 'verb-meaning-coverage')
FileUtils.mkdir_p(out_dir)
csv_path = File.join(out_dir, 'coverage.csv')
CSV.open(csv_path, 'w', write_headers: true,
         headers: %w[language infinitive meaning status]) do |csv|
  rows.each { |row| csv << row.values }
end

puts "Target language: #{TARGET}"
puts "Total infinitives checked: #{rows.length}"
puts
puts '| Language | Total | Verified meanings | Not found / not verified |'
puts '|---|---:|---:|---:|'
rows.group_by { |row| row[:language] }.sort.each do |language, group|
  found = group.count { |row| row[:meaning] != '' }
  puts "| #{language} | #{group.length} | #{found} | #{group.length - found} |"
end
puts
puts "CSV: #{csv_path}"
