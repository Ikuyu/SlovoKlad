#!/usr/bin/env ruby
# frozen_string_literal: true

require 'csv'
require 'json'
require 'fileutils'
require_relative '../models/composite_verb_lemma_validator'

input_path = ARGV.fetch(0, 'tmp/cygnet/cygnet-verb-coverage.csv')
output_path = ARGV.fetch(1, 'tmp/cygnet/cygnet-verb-coverage-validated.csv')
summary_path = ARGV.fetch(2, 'tmp/cygnet/validation-summary.md')

rows = CSV.read(input_path, headers: true)
row_candidates = {}
all_candidates = []

rows.each do |row|
  key = [row['source_language'], row['source_lemma']]
  details = JSON.parse(row['synset_details'].to_s.empty? ? '{}' : row['synset_details'])
  candidates = details.values.flat_map { |item| Array(item['dutch_verbs']) }.uniq
  row_candidates[key] = candidates
  all_candidates.concat(candidates)
end

all_candidates.uniq!
validator = WiktionaryVerbLemmaValidator.new
validation = {}
temporary_errors = []

all_candidates.each_slice(40) do |batch|
  begin
    result = validator.verb_candidates?(language: 'nl', candidates: batch)
    batch.each { |candidate| validation[candidate] = result.fetch(candidate, false) }
  rescue StandardError => error
    batch.each { |candidate| validation[candidate] = nil }
    temporary_errors << "#{error.class}: #{error.message}"
    warn "Temporary/validation error for batch: #{error.class}: #{error.message}"
  end
end

FileUtils.mkdir_p(File.dirname(output_path))
CSV.open(output_path, 'w', write_headers: true,
         headers: %w[source_language source_lemma source_match cygnet_candidates confirmed_dutch_verbs unconfirmed_dutch_verbs validation_status]) do |csv|
  rows.each do |row|
    key = [row['source_language'], row['source_lemma']]
    candidates = row_candidates.fetch(key, [])
    confirmed = candidates.select { |candidate| validation[candidate] == true }
    unconfirmed = candidates.select { |candidate| validation[candidate] == false }
    temporary = candidates.any? { |candidate| validation[candidate].nil? }
    status = if confirmed.any?
               'dutch_verb_confirmed'
             elsif temporary
               'temporary_validation_error'
             elsif candidates.empty?
               'no_cygnet_candidate'
             else
               'no_dutch_verb_confirmed'
             end
    csv << [
      row['source_language'], row['source_lemma'], row['source_match'],
      candidates.join(' | '), confirmed.join(' | '), unconfirmed.join(' | '), status
    ]
  end
end

summary = []
summary << '| Brontaal | Getest | Cygnet-koppeling | Minstens één Nederlands werkwoord bevestigd | Geen bevestigd werkwoord | Tijdelijke controlefout |'
summary << '|---|---:|---:|---:|---:|---:|'
rows.map { |row| row['source_language'] }.uniq.each do |language|
  subset = rows.select { |row| row['source_language'] == language }
  confirmed = subset.count do |row|
    row_candidates.fetch([language, row['source_lemma'],], []).any? { |candidate| validation[candidate] == true }
  end
  temporary = subset.count do |row|
    candidates = row_candidates.fetch([language, row['source_lemma']], [])
    candidates.any? { |candidate| validation[candidate].nil? } && candidates.none? { |candidate| validation[candidate] == true }
  end
  raw = subset.count { |row| row['status'] == 'dutch_verb_found' }
  no_confirmed = subset.length - confirmed - temporary
  summary << "| #{language} | #{subset.length} | #{raw} | #{confirmed} | #{no_confirmed} | #{temporary} |"
end

summary << ''
summary << "Validated unique Dutch candidates: #{validation.length}."
summary << "Confirmed as Dutch verbs by Wiktionary: #{validation.count { |_word, value| value == true }}."
summary << "Not confirmed: #{validation.count { |_word, value| value == false }}."
summary << "Temporary/unresolved batches: #{temporary_errors.length}."
summary << ''
summary << 'This is a conservative POS check of Cygnet candidates, not a semantic equivalence review.'
summary << 'A source lemma counts as usable only when at least one of its Dutch candidates is confirmed as a Dutch verb.'
summary << ''
summary << "CSV: #{output_path}"

File.write(summary_path, summary.join("\n") + "\n")
puts summary.join("\n")
