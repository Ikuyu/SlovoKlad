# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'

# Reads structured verb senses from Kaikki and, when needed, translates
# English glosses in one LibreTranslate batch. Translation is optional:
# without a configured service, direct dictionary translations still work.
class WiktionaryMeaningFetcher
  KAIKKI_BASE_URL = 'https://kaikki.org/dictionary'.freeze
  DEFAULT_TRANSLATION_URL = 'https://libretranslate.com/translate'.freeze
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad; verb meaning lookup)'.freeze
  LANGUAGE_NAMES = {
    'en' => 'English', 'de' => 'German', 'ru' => 'Russian',
    'fr' => 'French', 'es' => 'Spanish', 'it' => 'Italian',
    'he' => 'Hebrew', 'pt' => 'Portuguese', 'ja' => 'Japanese',
    'nl' => 'Dutch'
  }.freeze

  def initialize(open_timeout: 8, read_timeout: 30)
    @open_timeout = open_timeout
    @read_timeout = read_timeout
    @entry_cache = {}
  end

  def validate_meaning_language!(meaning_language)
    code = meaning_language.to_s.strip.downcase
    return true if LANGUAGE_NAMES.key?(code)

    raise ArgumentError, "Unsupported meaning language code: #{meaning_language.inspect}."
  end

  def fetch(infinitive, word_language:, meaning_language:)
    fetch_many([infinitive], word_language: word_language, meaning_language: meaning_language)
      .fetch(normalize_title(infinitive), nil)
  end

  def fetch_many(infinitives, word_language:, meaning_language:)
    source = normalize_code(word_language)
    target = normalize_code(meaning_language)
    validate_meaning_language!(source)
    validate_meaning_language!(target)

    records = Array(infinitives).map { |word| word.to_s.strip }.reject(&:empty?).uniq.filter_map do |word|
      entries = dictionary_entries(word, source)
      verbs = entries.select { |entry| entry['pos'].to_s.casecmp?('verb') }
      next if verbs.empty?

      [normalize_title(word), verbs]
    end

    results = {}
    pending_glosses = []
    records.each do |word, entries|
      direct = direct_translations(entries, target)
      accepted = direct.find { |candidate| target_verb?(candidate, target) }
      results[word] = accepted if accepted
      next if accepted || target == 'en'

      glosses = english_glosses(entries)
      pending_glosses.concat(glosses)
    end

    translations = translate_many(pending_glosses.uniq, target)
    records.each do |word, entries|
      next if results.key?(word) || target == 'en'

      english_glosses(entries).each do |gloss|
        translated = translations[gloss]
        next if translated.to_s.empty?

        translated.split(/[,;\n]/).map(&:strip).reject(&:empty?).each do |candidate|
          if target_verb?(candidate, target)
            results[word] = candidate
            break
          end
        end
        break if results.key?(word)
      end
    end
    results
  end

  private

  def normalize_code(value)
    value.to_s.strip.downcase
  end

  def normalize_title(value)
    value.to_s.unicode_normalize(:nfc).strip.downcase
  end

  def dictionary_entries(word, language)
    key = [language, normalize_title(word)]
    return @entry_cache[key] if @entry_cache.key?(key)

    response = request(dictionary_uri(word, language))
    return @entry_cache[key] = [] if response.code.to_i == 404
    raise IOError, "Kaikki returned HTTP #{response.code} for #{word} (#{language})." unless response.is_a?(Net::HTTPSuccess)

    @entry_cache[key] = response.body.lines.filter_map do |line|
      entry = JSON.parse(line)
      next unless entry.is_a?(Hash)
      next unless entry['lang_code'].to_s.casecmp?(language)
      next unless normalize_title(entry['word']) == normalize_title(word)

      entry
    end
  end

  def dictionary_uri(word, language)
    language_name = LANGUAGE_NAMES.fetch(language)
    normalized = word.to_s.unicode_normalize(:nfc)
    characters = normalized.chars
    raise ArgumentError, 'Cannot look up an empty dictionary entry.' if characters.empty?

    segments = [characters.first, characters.first(2).join, normalized]
    encoded = segments.map { |segment| URI::DEFAULT_PARSER.escape(segment, /[^A-Za-z0-9_.~-]/) }
    URI("#{KAIKKI_BASE_URL}/#{language_name}/meaning/#{encoded.join('/')}.jsonl")
  end

  def direct_translations(entries, target)
    entries.flat_map do |entry|
      Array(entry['senses']).flat_map do |sense|
        Array(sense['translations']).filter_map do |translation|
          next unless translation.is_a?(Hash)
          next unless (translation['lang_code'] || translation['code']).to_s.casecmp?(target)

          value = translation['word'].to_s.strip
          value unless value.empty?
        end
      end
    end.uniq
  end

  def english_glosses(entries)
    entries.flat_map do |entry|
      Array(entry['senses']).flat_map { |sense| Array(sense['glosses']) }
    end.map { |gloss| gloss.to_s.strip.sub(/\Ato\s+/i, '') }.reject(&:empty?).uniq
  end

  def translate_many(glosses, target)
    return {} if glosses.empty?

    endpoint = ENV.fetch('LIBRETRANSLATE_URL', DEFAULT_TRANSLATION_URL)
    api_key = ENV['LIBRETRANSLATE_API_KEY'].to_s.strip
    uri = URI(endpoint)
    payload = { q: glosses, source: 'en', target: target }
    payload[:api_key] = api_key unless api_key.empty?

    request = Net::HTTP::Post.new(uri)
    request['Accept'] = 'application/json'
    request['Content-Type'] = 'application/json'
    request['User-Agent'] = USER_AGENT
    request.body = JSON.generate(payload)

    response = Net::HTTP.start(
      uri.host, uri.port, use_ssl: uri.scheme == 'https',
      open_timeout: @open_timeout, read_timeout: @read_timeout
    ) { |http| http.request(request) }

    unless response.is_a?(Net::HTTPSuccess)
      warn "Translation skipped: LibreTranslate returned HTTP #{response.code}. Configure LIBRETRANSLATE_URL and, if required, LIBRETRANSLATE_API_KEY."
      return {}
    end

    data = JSON.parse(response.body)
    translated = data['translatedText']
    unless translated.is_a?(Array) && translated.length == glosses.length
      warn 'Translation skipped: LibreTranslate returned an unexpected batch response.'
      return {}
    end

    glosses.zip(translated).to_h
  rescue JSON::ParserError, SocketError, SystemCallError, Timeout::Error => error
    warn "Translation skipped: #{error.class}: #{error.message}"
    {}
  end

  def target_verb?(candidate, target)
    return false if candidate.to_s.strip.empty?

    dictionary_entries(candidate, target).any? do |entry|
      entry['pos'].to_s.casecmp?('verb')
    end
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
end
