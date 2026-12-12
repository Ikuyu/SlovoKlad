#!/usr/bin/env ruby
# frozen_string_literal: true

require 'csv'
require 'json'
require 'net/http'
require 'uri'
require 'timeout'
require 'fileutils'

ROOT = File.expand_path('..', __dir__)
DATA_DIR = File.join(ROOT, 'data', 'verb_tables', 'initial')
API_BASE = 'https://api.wiktapi.dev/v1/en/word'
TARGET = ENV.fetch('MEANING_LANGUAGE', 'nl').downcase
DELAY = Float(ENV.fetch('REQUEST_DELAY', '0.15'))
OPEN_TIMEOUT = 10
READ_TIMEOUT = 20

def request_entry(word, language)
  escaped = URI::DEFAULT_PARSER.escape(word, /[^A-Za-z0-9_.~-]/)
  uri = URI("#{API_BASE}/#{escaped}")
  uri.query = URI.encode_www_form(lang: language)
  request = Net::HTTP::Get.new(uri)
  request['User-Agent'] = 'SlovoKlad/1.0 (verb meaning coverage diagnostic)'
  request['Accept'] = 'application/json'

  response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                             open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
    http.request(request)
  end
  return [nil, 'not_found'] if response.code == '404'
  return [nil, "http_#{response.code}"] unless response.is_a?(Net::HTTPSuccess)

  payload = JSON.parse(response.body)
  return [nil, 'invalid_payload'] unless payload['entries'].is_a?(Array)

  [payload, nil]
rescue JSON::ParserError
  [nil, 'invalid_json']
rescue IOError, SystemCallError, SocketError, Timeout::Error => e
  [nil, e.class.name]
end

files = Dir.glob(File.join(DATA_DIR, '*.json')).sort
datasets = files.filter_map do |path|
  data = JSON.parse(File.read(path))
  next if %w[en de].include?(data['language'].to_s.downcase)

  [data['language'].to_s.downcase, Array(data['verbs'])]
end

rows = []
datasets.each do |language, verbs|
  verbs.each do |verb|
    word = verb.fetch('infinitive')
    payload, error = request_entry(word, language)
    entries = payload ? Array(payload['entries']).select do |entry|
      entry['pos'].to_s.casecmp?('verb') && entry['lang_code'].to_s.casecmp?(language)
    end : []

    direct = entries.flat_map do |entry|
      Array(entry['translations']).filter_map do |translation|
        next unless translation.is_a?(Hash) && translation['lang_code'].to_s.casecmp?(TARGET)
        translation['word'] || translation['word_form'] || translation['term']
      end
    end.map(&:to_s).map(&:strip).reject(&:empty?).uniq

    glosses = entries.flat_map do |entry|
      Array(entry['senses']).flat_map { |sense| Array(sense['glosses']) }
    end.map(&:to_s).map(&:strip).reject(&:empty?).uniq

    rows << {
      language: language, infinitive: word,
      direct_target: direct.join('; '), english_glosses: glosses.first(2).join('; '),
      status: error || (direct.any? ? 'direct_translation' : (glosses.any? ? 'english_gloss_only' : 'no_usable_entry'))
    }
    sleep DELAY if DELAY.positive?
  end
end

out_dir = File.join(ROOT, 'tmp', 'verb-meaning-coverage')
FileUtils.mkdir_p(out_dir)
csv_path = File.join(out_dir, 'coverage.csv')
CSV.open(csv_path, 'w', write_headers: true,
         headers: %w[language infinitive direct_target english_glosses status]) do |csv|
  rows.each { |row| csv << row.values }
end

puts "Target language: #{TARGET}"
puts "Total infinitives checked: #{rows.length}"
puts
puts '| Language | Total | Direct target translation | English gloss only | No usable entry | API errors |'
puts '|---|---:|---:|---:|---:|---:|'
rows.group_by { |row| row[:language] }.sort.each do |language, group|
  direct = group.count { |row| row[:direct_target] != '' }
  gloss = group.count { |row| row[:direct_target] == '' && row[:english_glosses] != '' && row[:status] == 'english_gloss_only' }
  errors = group.count { |row| row[:status].match?(/http_|Timeout|SocketError|IOError|invalid_/) }
  none = group.length - direct - gloss - errors
  puts "| #{language} | #{group.length} | #{direct} | #{gloss} | #{none} | #{errors} |"
end
puts
puts "CSV: #{csv_path}"
