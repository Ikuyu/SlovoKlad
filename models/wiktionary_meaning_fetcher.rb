# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require 'timeout'

# Resolves verb meanings from English Wiktionary and structured dictionary fallbacks.
class WiktionaryMeaningFetcher
  API_URL = 'https://en.wiktionary.org/w/api.php'
  WIKTAPI_URL = 'https://api.wiktapi.dev/v1/en/word'
  MYMEMORY_URL = 'https://api.mymemory.translated.net/get'
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad; Wiktionary meaning import)'
  BATCH_SIZE = 40
  FALLBACK_OPEN_TIMEOUT = 3
  FALLBACK_READ_TIMEOUT = 5

  attr_reader :mymemory_quota_exceeded

  def initialize
    @mymemory_quota_exceeded = false
    @wiktapi_unavailable = false
    @validated_languages = {}
    @language_names = {}
  end

  def validate_language!(language_code)
    code = normalize_code(language_code)
    raise ArgumentError, 'Meaning language code is not a valid Wiktionary language code.' unless code.match?(/\A[a-z][a-z0-9-]{1,19}\z/)
    return code if @validated_languages[code]

    result = api_request(
      action: 'expandtemplates',
      text: "{{#invoke:languages/templates|exists|#{code}}}",
      prop: 'wikitext',
      format: 'json'
    )
    supported = result.dig('expandtemplates', 'wikitext').to_s.strip
    raise ArgumentError, "Wiktionary does not support meaning language '#{code}'." unless supported == '1'

    @validated_languages[code] = true
    code
  end

  # Returns only translations found in the selected source-language entry.
  def fetch_meanings(verbs, source_language:, target_language:)
    target = validate_language!(target_language)
    source = source_language.to_s.strip.downcase
    source_name = wiktionary_language_name(source)
    return {} unless source_name

    words = Array(verbs).map { |verb| verb.infinitive.to_s.strip }.reject(&:empty?).uniq
    results = {}

    words.each_slice(BATCH_SIZE) do |batch|
      response = api_request(
        action: 'query',
        prop: 'revisions',
        rvprop: 'content',
        rvslots: 'main',
        redirects: true,
        titles: batch.join('|'),
        format: 'json',
        formatversion: '2'
      )
      pages = response.dig('query', 'pages')
      raise IOError, 'Wiktionary returned an invalid page response.' unless pages.is_a?(Array)

      aliases = {}
      %w[normalized converted redirects].each do |key|
        Array(response.dig('query', key)).each do |entry|
          aliases[normalize_lemma(entry['from'])] = normalize_lemma(entry['to'])
        end
      end

      pages.each do |page|
        next if page['missing']

        content = page.dig('revisions', 0, 'slots', 'main', 'content')
        next unless content.is_a?(String)

        meaning = extract_translation(content, source_name, target)
        results[normalize_lemma(page['title'])] = meaning unless meaning.to_s.empty?
      end

      words.each do |word|
        key = normalize_lemma(word)
        key = aliases[key] while aliases.key?(key) && aliases[key] != key
        results[normalize_lemma(word)] = results[key] if results[key]
      end
    end

    # Structured-data fallback for entries without usable Wiktionary templates.
    words.reject { |word| results[normalize_lemma(word)] }.each do |word|
      meaning = fetch_wiktapi_translation(word, source, target)
      meaning ||= fetch_english_gloss_translation(word, source, target) unless @wiktapi_unavailable
      results[normalize_lemma(word)] = meaning if meaning
    end

    words.each_with_object({}) do |word, hash|
      meaning = results[normalize_lemma(word)]
      hash[word] = meaning if meaning
    end
  end

  # Resolve the canonical section heading from Wiktionary itself. This also
  # supports custom verb-table language codes without maintaining a local list.
  def wiktionary_language_name(language_code)
    code = normalize_code(language_code)
    return @language_names[code] if @language_names.key?(code)

    result = api_request(
      action: 'expandtemplates',
      text: "{{#invoke:languages/templates|getCanonicalName|#{code}}}",
      prop: 'wikitext',
      format: 'json'
    )
    name = result.dig('expandtemplates', 'wikitext').to_s.strip
    @language_names[code] = name.empty? ? nil : name
  end

  private

  def api_request(parameters)
    uri = URI(API_URL)
    uri.query = URI.encode_www_form(parameters)
    request = Net::HTTP::Get.new(uri)
    request['User-Agent'] = USER_AGENT
    request['Accept'] = 'application/json'
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 45) do |http|
      http.request(request)
    end
    raise IOError, "Wiktionary request failed (HTTP #{response.code})." unless response.is_a?(Net::HTTPSuccess)

    parsed = JSON.parse(response.body)
    raise IOError, "Wiktionary API error: #{parsed.dig('error', 'info')}" if parsed['error']

    parsed
  rescue JSON::ParserError
    raise IOError, 'Wiktionary returned invalid JSON.'
  end

  def fetch_wiktapi_translation(word, source_code, target_code)
    escaped_word = URI::DEFAULT_PARSER.escape(word, /[^A-Za-z0-9_.~-]/)
    uri = URI("#{WIKTAPI_URL}/#{escaped_word}/translations")
    uri.query = URI.encode_www_form(lang: source_code)
    request = Net::HTTP::Get.new(uri)
    request['User-Agent'] = USER_AGENT
    request['Accept'] = 'application/json'

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: FALLBACK_OPEN_TIMEOUT, read_timeout: FALLBACK_READ_TIMEOUT) do |http|
      http.request(request)
    end
    return nil if response.code == '404'
    unless response.is_a?(Net::HTTPSuccess)
      @wiktapi_unavailable = true if response.code.to_i >= 500 || response.code.to_i == 429
      return nil
    end

    payload = JSON.parse(response.body)
    entries = payload['translations']
    return nil unless entries.is_a?(Array)

    values = entries.select do |entry|
      entry['pos'].to_s.casecmp?('verb') && entry['lang_code'].to_s.casecmp?(source_code)
    end.flat_map do |entry|
      Array(entry['translations']).filter_map do |translation|
        next unless translation.is_a?(Hash) && translation['lang_code'].to_s.casecmp?(target_code)

        translation['word'] || translation['word_form'] || translation['term']
      end
    end
    cleaned = values.map { |value| clean_wikitext(value) }.reject(&:empty?).uniq
    cleaned.empty? ? nil : cleaned.join('; ')
  rescue JSON::ParserError
    nil
  rescue IOError, SystemCallError, Timeout::Error
    @wiktapi_unavailable = true
    nil
  end

  def fetch_english_gloss_translation(word, source_code, target_code)
    return nil if @wiktapi_unavailable

    escaped_word = URI::DEFAULT_PARSER.escape(word, /[^A-Za-z0-9_.~-]/)
    uri = URI("#{WIKTAPI_URL}/#{escaped_word}/definitions")
    uri.query = URI.encode_www_form(lang: source_code)
    request = Net::HTTP::Get.new(uri)
    request['User-Agent'] = USER_AGENT
    request['Accept'] = 'application/json'

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: FALLBACK_OPEN_TIMEOUT, read_timeout: FALLBACK_READ_TIMEOUT) do |http|
      http.request(request)
    end
    return nil if response.code == '404'
    unless response.is_a?(Net::HTTPSuccess)
      @wiktapi_unavailable = true if response.code.to_i >= 500 || response.code.to_i == 429
      return nil
    end

    payload = JSON.parse(response.body)
    definitions = payload['definitions']
    return nil unless definitions.is_a?(Array)

    glosses = definitions.select do |entry|
      entry['pos'].to_s.casecmp?('verb') && entry['lang_code'].to_s.casecmp?(source_code)
    end.flat_map do |entry|
      Array(entry['senses']).flat_map { |sense| Array(sense['glosses']) }
    end.map { |gloss| gloss.to_s.strip }.reject(&:empty?).uniq.first(2)

    translated = []
    glosses.each do |gloss|
      break if mymemory_quota_exceeded

      value = translate_english_gloss(gloss, target_code)
      translated << value if value
    end
    translated.uniq!
    translated.empty? ? nil : translated.join('; ')
  rescue JSON::ParserError
    nil
  rescue IOError, SystemCallError, Timeout::Error
    @wiktapi_unavailable = true
    nil
  end

  def translate_english_gloss(gloss, target_code)
    return nil if mymemory_quota_exceeded

    uri = URI(MYMEMORY_URL)
    uri.query = URI.encode_www_form(q: gloss, langpair: "en|#{target_code}", mt: 1)
    request = Net::HTTP::Get.new(uri)
    request['User-Agent'] = USER_AGENT
    request['Accept'] = 'application/json'

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: FALLBACK_OPEN_TIMEOUT, read_timeout: FALLBACK_READ_TIMEOUT) do |http|
      http.request(request)
    end
    unless response.is_a?(Net::HTTPSuccess)
      @mymemory_quota_exceeded = true if response.code.to_i == 429
      return nil
    end

    payload = JSON.parse(response.body)
    details = payload['responseDetails'].to_s
    status = payload['responseStatus'].to_i
    if status == 429 || details.match?(/quota|daily|limit|available free translations|too many requests/i)
      @mymemory_quota_exceeded = true
      return nil
    end
    return nil unless status == 200

    translated = payload.dig('responseData', 'translatedText').to_s.strip
    return nil if translated.empty? || translated.casecmp?(gloss)

    clean_wikitext(translated)
  rescue JSON::ParserError, IOError, SystemCallError, Timeout::Error
    nil
  end

  def extract_translation(wikitext, source_language_name, target_code)
    sections = wikitext.split(/^(==[^=].*?==)\s*$/)
    heading_index = sections.each_index.find do |index|
      index.odd? && sections[index].delete('=').strip.casecmp?(source_language_name)
    end
    return nil unless heading_index

    body = sections[heading_index + 1].to_s
    part_of_speech_sections = body.split(/^(===[^=].*?===)\s*$/)
    verb_bodies = part_of_speech_sections.each_index.filter_map do |index|
      next unless index.odd? && part_of_speech_sections[index].delete('=').strip.match?(/\AVerb(?:\s+\d+)?\z/i)

      part_of_speech_sections[index + 1].to_s
    end
    return nil if verb_bodies.empty?

    template_pattern = /\{\{(?:t(?:\+check|\+|-check)?|tt(?:\+check|\+|-check)?|t-simple|l)\s*\|\s*#{Regexp.escape(target_code)}\s*\|\s*([^|}\n]+)/i
    values = verb_bodies.flat_map do |verb_body|
      translation_sections = verb_body.split(/^={4,}\s*Translations\s*={4,}\s*$/i).drop(1)
      translation_sections.flat_map do |section|
        translation_section = section.split(/^={4,}[^=].*?={4,}\s*$/, 2).first.to_s
        translation_section.scan(template_pattern).flatten
      end
    end
    result = values.map { |value| clean_wikitext(value) }.reject(&:empty?).uniq.join('; ')
    result.empty? ? nil : result
  end

  def clean_wikitext(value)
    value.to_s.gsub(/\[\[([^\]|]+\|)?([^\]]+)\]\]/, '\2')
         .gsub(/<[^>]*>/, '')
         .gsub(/'''?/, '')
         .gsub(/\{\{[^{}]*\}\}/, '')
         .strip
  end

  def normalize_code(value)
    value.to_s.strip.downcase
  end

  def normalize_lemma(value)
    value.to_s.strip.unicode_normalize(:nfc).downcase.tr('_', ' ')
  end
end
