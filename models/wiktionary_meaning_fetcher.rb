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

  # Translation availability is checked per word on the source-language
  # Wiktionary page; the target language need not have its own Wiktionary edition.
  def validate_meaning_language!(meaning_language)
    code = meaning_language.to_s.strip
    return true if code.match?(/\A[a-z]{2,3}\z/i)

    raise ArgumentError, "Invalid meaning language code: #{meaning_language.inspect}."
  end

  # Fetch one or more source-language Wiktionary pages in a single API request.
  # MediaWiki supports up to 50 titles per query for anonymous clients.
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

    document = JSON.parse(response.body)
    pages = document.dig('query', 'pages')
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

  def extract_wiktionary_translation_templates(wikitext, meaning_language)
    return [] unless wikitext.is_a?(String)

    # French Wiktionary uses trad, trad+ and trad- (including checked variants).
    # English-style t templates are also used by several source editions.
    accepted_templates = %w[
      перев перевод t t+ t-check t+check trad trad+ trad- trad-check trad+check ü
    ]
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

      extract_linked_terms(value)
    end

    # Hebrew Wiktionary uses a language-name keyed template, e.g.
    # {{תרגומי שפות|הולנדית=[[spreken]]}} rather than ISO-code parameters.
    hebrew_translations = []
    target_names = HEBREW_TARGET_LANGUAGE_NAMES[meaning_language.to_s.downcase]
    if target_names
      wikitext.scan(/\{\{תרגומי שפות\|([\s\S]*?)\}\}/).each do |match|
        parameters = match.first
        target_names.each do |language_name|
          value = parameters[/\|\s*#{Regexp.escape(language_name)}\s*=\s*([^|]*)/m, 1]
          hebrew_translations.concat(extract_linked_terms(value)) if value
        end
      end
    end

    (direct_translations + block_translations + hebrew_translations).reject(&:empty?).uniq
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

    # Do not sleep/retry on HTTP 429: bulk imports must keep moving.
    # The caller records the failed lookup and continues with the next verb.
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
