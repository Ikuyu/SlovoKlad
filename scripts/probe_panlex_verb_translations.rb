#!/usr/bin/env ruby
# frozen_string_literal: true

# Diagnostic only: inspect PanLex's direct English/German/Russian -> Dutch
# candidates. This does not write application data or accept translations.
require 'json'
require 'net/http'
require 'uri'

ENDPOINT = URI('https://api.panlex.org/ex')
QUERIES = [
  { label: 'English be', source_uid: 'eng-000', word: 'be' },
  { label: 'German sein', source_uid: 'deu-000', word: 'sein' },
  { label: 'Russian быть', source_uid: 'rus-000', word: 'быть' }
].freeze

def panlex_post(payload)
  request = Net::HTTP::Post.new(ENDPOINT)
  request['Content-Type'] = 'application/json'
  request['Accept'] = 'application/json'
  request.body = JSON.generate(payload)

  response = Net::HTTP.start(
    ENDPOINT.host, ENDPOINT.port, use_ssl: true,
    open_timeout: 15, read_timeout: 45
  ) { |http| http.request(request) }

  unless response.is_a?(Net::HTTPSuccess)
    raise "PanLex HTTP #{response.code}: #{response.body.to_s[0, 1000]}"
  end

  JSON.parse(response.body)
end

QUERIES.each do |query|
  payload = {
    'uid' => ['nld-000'],
    'trtt' => [query.fetch(:word)],
    'truid' => [query.fetch(:source_uid)],
    'include' => 'trq',
    'sort' => 'trq desc'
  }

  puts "\n=== #{query.fetch(:label)} -> Dutch ==="
  puts JSON.pretty_generate(panlex_post(payload))
  sleep 0.6
end
