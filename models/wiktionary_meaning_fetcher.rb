# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'

# Looks up Wiktionary definitions through the structured WiktAPI service.
class WiktionaryMeaningFetcher
  BASE_URL = 'https://api.wiktapi.dev/v1'.freeze
  USER_AGENT = 'SlovoKlad/1.0 (verb meaning lookup)'.freeze

  def initialize(open_timeout: 5, read_timeout: 15)
    @open_timeout = open_timeout
    @read_timeout = read_timeout
  end

  # Check the requested Wiktionary edition once before starting a bulk lookup.
  def validate_meaning_language!(meaning_language)
    uri = URI("#{BASE_URL}/editions")
    response = request(uri)
    unless response.is_a?(Net::HTTPSuccess)
      raise IOError, "WiktAPI could not list available editions (HTTP #{response.code})."
    end

    document = JSON.parse(response.body)
    editions = document.is_a?(Hash) ? document['editions'] : nil
    unless editions.is_a?(Array) && editions.all? { |edition| edition.is_a?(String) }
      raise IOError, 'WiktAPI returned an unexpected editions response.'
    end

    return true if editions.include?(meaning_language.to_s.downcase)

    raise IOError, "WiktAPI does not provide the '#{meaning_language}' Wiktionary edition. Available editions: #{editions.join(', ')}."
  rescue JSON::ParserError
    raise IOError, 'WiktAPI returned invalid JSON while checking available editions.'
  end

  # The edition selects the gloss language; lang filters the infinitive language.
  def fetch(infinitive, word_language:, meaning_language:)
    word = infinitive.to_s.strip
    return nil if word.empty?

    uri = URI("#{BASE_URL}/#{escape_segment(meaning_language)}/word/#{escape_segment(word)}")
    uri.query = URI.encode_www_form(lang: word_language)
    response = request(uri)

    return nil if response.code.to_i == 404
    unless response.is_a?(Net::HTTPSuccess)
      raise IOError, "WiktAPI returned HTTP #{response.code} for #{word}."
    end

    extract_verb_glosses(JSON.parse(response.body), word_language).first
  rescue JSON::ParserError
    raise IOError, "WiktAPI returned invalid JSON for #{word}."
  end

  private

  def request(uri)
    http_request = Net::HTTP::Get.new(uri)
    http_request['Accept'] = 'application/json'
    http_request['User-Agent'] = USER_AGENT

    Net::HTTP.start(
      uri.host, uri.port, use_ssl: true,
      open_timeout: @open_timeout, read_timeout: @read_timeout
    ) { |http| http.request(http_request) }
  end

  def escape_segment(value)
    URI.encode_www_form_component(value.to_s).gsub('+', '%20')
  end

  def extract_verb_glosses(document, word_language)
    entries = document.is_a?(Hash) ? document['entries'] : nil
    return [] unless entries.is_a?(Array)

    entries.select do |entry|
      entry.is_a?(Hash) &&
        entry['lang_code'].to_s.casecmp?(word_language.to_s) &&
        entry['pos'].to_s.casecmp?('verb')
    end.flat_map do |entry|
      Array(entry['senses']).filter_map do |sense|
        next unless sense.is_a?(Hash)

        Array(sense['glosses']).filter_map do |gloss|
          text = gloss.to_s.strip
          text unless text.empty?
        end.first
      end
    end.uniq
  end
end
