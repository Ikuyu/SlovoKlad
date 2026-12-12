# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'

# Looks up translations directly from source-language Wiktionary pages.
class WiktionaryMeaningFetcher
  BASE_URL = 'https://api.wiktapi.dev/v1'.freeze
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad; verb meaning lookup)'.freeze
  TRANSLATION_FALLBACK_EDITION = 'en'.freeze
  HEBREW_TARGET_LANGUAGE_NAMES = {
    'nl' => ['הולנדית'],
    'en' => ['אנגלית'],
    'fr' => ['צרפתית'],
    'de' => ['גרמנית'],
    'es' => ['ספרדית'],
    'it' => ['איטלקית'],
    'ru' => ['רוסית']
  }.freeze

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

    fetch_source_wiktionary_translations(words, word_language, meaning_language)
  rescue JSON::ParserError
    raise IOError, "Wiktionary returned invalid JSON for #{words.join(', ')}."
  end

  private

  def fetch_verb_gloss(word, word_language, meaning_language)
    uri = word_uri(meaning_language, word)
    uri.query = URI.encode_www_form(lang: word_language)
    response = request(uri)
    return nil if response.code.to_i == 404
    raise IOError, "WiktAPI returned HTTP #{response.code} for #{word}." unless response.is_a?(Net::HTTPSuccess)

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

  def fetch_source_wiktionary_translations(words, word_language, meaning_language)
    return {} unless word_language.to_s.match?(/\A[a-z][a-z0-9-]*\z/i)

    uri = URI("https://#{word_language}.wiktionary.org/w/api.php")
    uri.query = URI.encode_www_form(
      action: 'query', prop: 'revisions', rvprop: 'content', rvslots: 'main',
      titles: words.join('|'), format: 'json', formatversion: 2
    )
    response = request(uri)
    return {} if response.code.to_i == 404
    unless response.is_a?(Net::HTTPSuccess)
      raise IOError, "Wiktionary returned HTTP #{response.code} for #{word_language}:#{words.first} (batch of #{words.length})."
    end

    pages = JSON.parse(response.body).dig('query', 'pages')
    return {} unless pages.is_a?(Array)

    pages.each_with_object({}) do |page, translations|
      next unless page.is_a?(Hash) && !page.key?('missing')

      title = page['title'].to_s
      wikitext = page.dig('revisions', 0, 'slots', 'main', 'content')
      translation = extract_wiktionary_translation_templates(wikitext, meaning_language).first
      translations[normalize_title(title)] = translation unless translation.to_s.empty?
    end
  end

  def normalize_title(value)
    value.to_s.unicode_normalize(:nfc).strip.downcase
  end

  # Return balanced template bodies, including outer templates containing
  # nested templates. A flat regular expression silently missed those entries.
  def template_bodies(wikitext)
    bodies = []
    stack = []
    position = 0

    while (opening = wikitext.index('{{', position))
      closing = wikitext.index('}}', position)
      if closing && closing < opening
        body_start = stack.pop
        bodies << wikitext[body_start...closing] if body_start
        position = closing + 2
      else
        stack << opening + 2
        position = opening + 2
      end
    end

    while (closing = wikitext.index('}}', position))
      body_start = stack.pop
      bodies << wikitext[body_start...closing] if body_start
      position = closing + 2
    end

    bodies
  end

  def split_template_parameters(body)
    parts = []
    start = 0
    depth = 0
    index = 0

    while index < body.length
      if body[index, 2] == '{{'
        depth += 1
        index += 2
      elsif body[index, 2] == '}}'
        depth -= 1 if depth.positive?
        index += 2
      elsif body[index] == '|' && depth.zero?
        parts << body[start...index].strip
        start = index + 1
        index += 1
      else
        index += 1
      end
    end

    parts << body[start..].to_s.strip
    parts
  end

  def extract_wiktionary_translation_templates(wikitext, meaning_language)
    return [] unless wikitext.is_a?(String)

    accepted_templates = %w[
      перев перевод t t+ t-check t+check trad trad+ trad- trad-check trad+check ü
    ]
    direct_translations = []
    hebrew_translations = []
    target_names = HEBREW_TARGET_LANGUAGE_NAMES[meaning_language.to_s.downcase]

    template_bodies(wikitext).each do |body|
      parameters = split_template_parameters(body)
      template = parameters.shift.to_s.downcase.sub(/:.*/, '')

      if accepted_templates.include?(template) &&
         parameters.first.to_s.casecmp?(meaning_language.to_s)
        direct_translations.concat(extract_linked_terms(parameters[1]))
      elsif template == 'תרגומי שפות' && target_names
        parameters.each do |parameter|
          key, value = parameter.split('=', 2).map { |part| part&.strip }
          next unless value && target_names.any? { |name| key == name }

          hebrew_translations.concat(extract_linked_terms(value))
        end
      elsif template == 'перев-блок'
        parameters.each do |parameter|
          key, value = parameter.split('=', 2).map { |part| part&.strip }
          next unless value && key == meaning_language.to_s

          hebrew_translations.concat(extract_linked_terms(value))
        end
      end
    end

    (direct_translations + hebrew_translations).reject(&:empty?).uniq
  end

  def extract_linked_terms(value)
    text = value.to_s
    links = text.scan(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/).map do |link|
      (link[1].to_s.empty? ? link[0] : link[1]).strip
    end
    return links unless links.empty?

    clean = clean_wiktionary_translation(text)
    clean.split(/\s*,\s*/).reject(&:empty?)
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
    Net::HTTP.start(
      uri.host, uri.port, use_ssl: uri.scheme == 'https',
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
