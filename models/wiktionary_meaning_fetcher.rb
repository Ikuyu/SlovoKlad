# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require 'time'

# Looks up Wiktionary definitions through the structured WiktAPI service.
class WiktionaryMeaningFetcher
  BASE_URL = 'https://api.wiktapi.dev/v1'.freeze
  USER_AGENT = 'SlovoKlad/1.0 (verb meaning lookup)'.freeze
  TRANSLATION_FALLBACK_EDITION = 'en'.freeze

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
  # If that edition has no gloss, use English Wiktionary's translation table as
  # a language-neutral fallback and select the requested target language.
  def fetch(infinitive, word_language:, meaning_language:)
    word = infinitive.to_s.strip
    return nil if word.empty?

    definition = fetch_verb_gloss(word, word_language, meaning_language)
    return definition unless definition.to_s.strip.empty?
    return nil if meaning_language.to_s.casecmp?(TRANSLATION_FALLBACK_EDITION)

    translation = fetch_verb_translation(word, word_language, meaning_language)
    return translation unless translation.to_s.strip.empty?

    fetch_source_wiktionary_translation(word, word_language, meaning_language)
  rescue JSON::ParserError
    raise IOError, "WiktAPI returned invalid JSON for #{word}."
  end

  private

  def fetch_verb_gloss(word, word_language, meaning_language)
    uri = word_uri(meaning_language, word)
    uri.query = URI.encode_www_form(lang: word_language)
    response = request(uri)
    return nil if response.code.to_i == 404

    unless response.is_a?(Net::HTTPSuccess)
      raise IOError, "WiktAPI returned HTTP #{response.code} for #{word}."
    end

    extract_verb_glosses(JSON.parse(response.body), word_language).first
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

  # WiktAPI only indexes a limited set of Wiktionary editions. As a final
  # fallback, read the source-language Wiktionary page itself and extract
  # translation templates for the requested target language.
  def fetch_source_wiktionary_translation(word, word_language, meaning_language)
    return nil unless word_language.match?(/\A[a-z][a-z0-9-]*\z/i)

    uri = URI("https://#{word_language}.wiktionary.org/w/api.php")
    uri.query = URI.encode_www_form(
      action: 'query', prop: 'revisions', rvprop: 'content', rvslots: 'main',
      titles: word, format: 'json', formatversion: 2
    )
    response = request(uri)
    return nil if response.code.to_i == 404

    unless response.is_a?(Net::HTTPSuccess)
      raise IOError, "Wiktionary returned HTTP #{response.code} for #{word_language}:#{word}."
    end

    document = JSON.parse(response.body)
    pages = document.dig('query', 'pages')
    return nil unless pages.is_a?(Array)

    page = pages.first
    return nil unless page.is_a?(Hash) && !page.key?('missing')

    wikitext = page.dig('revisions', 0, 'slots', 'main', 'content')
    extract_wiktionary_translation_templates(wikitext, meaning_language).first
  end

  def extract_wiktionary_translation_templates(wikitext, meaning_language)
    return [] unless wikitext.is_a?(String)

    accepted_templates = %w[перев перевод t t+ trad trad+ ü]
    direct_translations = wikitext.scan(/\{\{([^{}]+)\}\}/).filter_map do |match|
      parameters = match.first.split('|', 3).map(&:strip)
      template = parameters.shift.to_s.downcase.sub(/:.*/, '')
      next unless accepted_templates.include?(template)
      next unless parameters.first.to_s.casecmp?(meaning_language.to_s)

      clean_wiktionary_translation(parameters[1])
    end

    # Russian Wiktionary stores translations in named-language parameters
    # inside {{перев-блок}}, e.g. |nl=[[denken]].
    block_translations = wikitext.scan(/\{\{перев-блок(?=[|\s])(.*?)\n\s*\}\}/m).flat_map do |match|
      block = match.first
      language_parameter = /(?:\A|\n|\|)\s*#{Regexp.escape(meaning_language.to_s)}\s*=\s*(.*?)(?=\n\s*\|?[a-z][a-z0-9-]*\s*=|\z)/im
      value = block[language_parameter, 1]
      next [] unless value

      value.scan(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/).map do |link|
        (link[1].to_s.empty? ? link[0] : link[1]).strip
      end
    end

    (direct_translations + block_translations).reject(&:empty?).uniq
  end

  def clean_wiktionary_translation(value)
    translated_word = value.to_s.gsub(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/) do
      Regexp.last_match(2).to_s.empty? ? Regexp.last_match(1) : Regexp.last_match(2)
    end
    translated_word.gsub(/<[^>]*>/, '').strip
  end

  def word_uri(edition, word, resource = nil)
    suffix = resource ? "/#{resource}" : ''
    URI("#{BASE_URL}/#{escape_segment(edition)}/word/#{escape_segment(word)}#{suffix}")
  end

  def request(uri)
    http_request = Net::HTTP::Get.new(uri)
    http_request['Accept'] = 'application/json'
    http_request['User-Agent'] = USER_AGENT

    retries = 0
    response = nil
    loop do
      response = Net::HTTP.start(
        uri.host, uri.port, use_ssl: uri.scheme == 'https',
        open_timeout: @open_timeout, read_timeout: @read_timeout
      ) { |http| http.request(http_request) }
      break unless response.code.to_i == 429 && retries < 3

      sleep(retry_delay(response, retries))
      retries += 1
    end
    response
  end

  def retry_delay(response, retry_number)
    retry_after = response['Retry-After'].to_s.strip
    return [[retry_after.to_f, 1].max, 60].min if retry_after.match?(/\\A\\d+(?:\\.\\d+)?\\z/)

    if !retry_after.empty?
      begin
        return [[Time.httpdate(retry_after) - Time.now, 1].max, 60].min
      rescue ArgumentError
        # Ignore malformed Retry-After headers and use exponential backoff.
      end
    end

    2**retry_number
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
