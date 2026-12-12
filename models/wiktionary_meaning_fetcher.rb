# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'

# Looks up verb translations from structured WiktAPI data.
class WiktionaryMeaningFetcher
  BASE_URL = 'https://api.wiktapi.dev/v1'.freeze
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad; verb meaning lookup)'.freeze
  TRANSLATION_FALLBACK_EDITION = 'en'.freeze

  def initialize(open_timeout: 5, read_timeout: 15)
    @open_timeout = open_timeout
    @read_timeout = read_timeout
  end

  def validate_meaning_language!(meaning_language)
    code = meaning_language.to_s.strip
    return true if code.match?(/\A[a-z]{2,3}\z/i)

    raise ArgumentError, "Invalid meaning language code: #{meaning_language.inspect}."
  end

  def fetch(infinitive, word_language:, meaning_language:)
    fetch_many([infinitive], word_language: word_language, meaning_language: meaning_language)
      .fetch(normalize_title(infinitive), nil)
  end

  def fetch_many(infinitives, word_language:, meaning_language:)
    words = Array(infinitives).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} if words.empty?

    fetch_source_verb_translations(words, word_language, meaning_language)
  rescue JSON::ParserError
    raise IOError, "WiktAPI returned invalid JSON for #{words.join(', ')}."
  end

  private

  def fetch_verb_gloss(word, word_language, _meaning_language)
    uri = word_uri(TRANSLATION_FALLBACK_EDITION, word, 'definitions')
    uri.query = URI.encode_www_form(lang: word_language)
    response = request(uri)
    return nil if response.code.to_i == 404
    raise IOError, "WiktAPI returned HTTP #{response.code} for #{word}." unless response.is_a?(Net::HTTPSuccess)

    extract_verb_glosses(JSON.parse(response.body), word_language)
  end

  def fetch_verb_translation(word, word_language, meaning_language)
    uri = word_uri(TRANSLATION_FALLBACK_EDITION, word, 'translations')
    uri.query = URI.encode_www_form(lang: word_language)
    response = request(uri)
    return nil if response.code.to_i == 404
    unless response.is_a?(Net::HTTPSuccess)
      raise IOError, "WiktAPI returned HTTP #{response.code} while looking up translations for #{word}."
    end

    extract_verb_translations(JSON.parse(response.body), word_language, meaning_language).first
  end

  def fetch_source_verb_translations(words, word_language, meaning_language)
    return {} unless word_language.to_s.match?(/\A[a-z][a-z0-9-]*\z/i)

    words.each_with_object({}) do |word, translations|
      # Prefer an explicit target-language translation attached to a verb entry.
      translation = fetch_verb_translation(word, word_language, meaning_language)

      # If no direct target-language entry exists, use the English verb gloss
      # as a bridge and look that verb up in the target language.
      if translation.to_s.empty? && meaning_language.to_s.downcase != 'en'
        english_glosses = fetch_verb_gloss(word, word_language, 'en')
        Array(english_glosses).each do |gloss|
          english_verb = gloss.to_s.strip.sub(/\Ato\s+/i, '')
          next if english_verb.empty? || english_verb.match?(/\s/)

          translation = fetch_verb_translation(english_verb, 'en', meaning_language)
          break unless translation.to_s.empty?
        end
      end

      translations[normalize_title(word)] = translation unless translation.to_s.empty?
    end
  end

  def normalize_title(value)
    value.to_s.unicode_normalize(:nfc).strip.downcase
  end

  def word_uri(edition, word, resource = nil)
    suffix = resource ? "/#{resource}" : ''
    URI("#{BASE_URL}/#{escape_segment(edition)}/word/#{escape_segment(word)}#{suffix}")
  end

  def request(uri)
    http_request = Net::HTTP::Get.new(uri)
    http_request['Accept'] = 'application/json'
    http_request['User-Agent'] = USER_AGENT
    Net::HTTP.start(
      uri.host, uri.port, use_ssl: uri.scheme == 'https',
      open_timeout: @open_timeout, read_timeout: @read_timeout
    ) { |http| http.request(http_request) }
  end

  def escape_segment(value)
    URI.encode_www_form_component(value.to_s).gsub('+', '%20')
  end

  def extract_verb_glosses(document, word_language)
    entries = document.is_a?(Hash) ? document['definitions'] : nil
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

  def extract_verb_translations(document, word_language, meaning_language)
    entries = document.is_a?(Hash) ? document['translations'] : nil
    return [] unless entries.is_a?(Array)

    entries.select do |entry|
      entry.is_a?(Hash) &&
        entry['lang_code'].to_s.casecmp?(word_language.to_s) &&
        entry['pos'].to_s.casecmp?('verb')
    end.flat_map do |entry|
      Array(entry['translations']).filter_map do |translation|
        next unless translation.is_a?(Hash)
        language_code = translation['lang_code'] || translation['code']
        next unless language_code.to_s.casecmp?(meaning_language.to_s)
        translated_word = translation['word'].to_s.strip
        translated_word unless translated_word.empty?
      end
    end.uniq
  end
end
