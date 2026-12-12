# frozen_string_literal: true

require 'cgi'
require 'json'
require 'net/http'
require 'uri'

# Looks up verb meanings in Kaikki's per-word JSONL data and translates
# English glosses through MyMemory when a direct target-language translation
# is not present. Target candidates are checked against the target dictionary.
class WiktionaryMeaningFetcher
  KAIKKI_BASE_URL = 'https://kaikki.org/dictionary'.freeze
  TRANSLATION_BASE_URL = 'https://api.mymemory.translated.net/get'.freeze
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad; verb meaning lookup)'.freeze
  LANGUAGE_NAMES = {
    'en' => 'English', 'de' => 'German', 'ru' => 'Russian',
    'fr' => 'French', 'es' => 'Spanish', 'it' => 'Italian',
    'he' => 'Hebrew', 'pt' => 'Portuguese', 'ja' => 'Japanese',
    'nl' => 'Dutch'
  }.freeze

  def initialize(open_timeout: 8, read_timeout: 20)
    @open_timeout = open_timeout
    @read_timeout = read_timeout
    @entry_cache = {}
    @translation_cache = {}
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

    Array(infinitives).map { |word| word.to_s.strip }.reject(&:empty?).uniq.each_with_object({}) do |word, result|
      entries = dictionary_entries(word, source)
      verb_entries = entries.select { |entry| entry['pos'].to_s.casecmp?('verb') }
      next if verb_entries.empty?

      direct = direct_translations(verb_entries, target)
      meaning = direct.find { |candidate| target_verb?(candidate, target) }
      meaning ||= translated_verb_gloss(verb_entries, target) unless target == 'en'
      result[normalize_title(word)] = meaning if meaning
    end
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
    characters = word.to_s.unicode_normalize(:nfc).chars
    raise ArgumentError, 'Cannot look up an empty dictionary entry.' if characters.empty?

    segments = [characters.first, characters.first(2).join, word.to_s.unicode_normalize(:nfc)]
    encoded = segments.map { |segment| URI::DEFAULT_PARSER.escape(segment, /[^A-Za-z0-9_.~-]/) }
    URI("#{KAIKKI_BASE_URL}/#{language_name}/meaning/#{encoded.join('/')}.jsonl")
  end

  def direct_translations(entries, target)
    entries.flat_map do |entry|
      senses = Array(entry['senses'])
      senses.flat_map do |sense|
        Array(sense['translations']).filter_map do |translation|
          next unless translation.is_a?(Hash)
          next unless (translation['lang_code'] || translation['code']).to_s.casecmp?(target)

          value = translation['word'].to_s.strip
          value unless value.empty?
        end
      end
    end.uniq
  end

  def translated_verb_gloss(entries, target)
    glosses = entries.flat_map do |entry|
      Array(entry['senses']).flat_map { |sense| Array(sense['glosses']) }
    end.map { |gloss| gloss.to_s.strip }.reject(&:empty?).uniq

    glosses.each do |gloss|
      translated = translate(gloss, target)
      next if translated.to_s.empty?

      candidates = translated.split(/[,;\n]/).map(&:strip).reject(&:empty?)
      candidates.each do |candidate|
        return candidate if target_verb?(candidate, target)
      end
    end
    nil
  end

  def translate(text, target)
    key = [text, target]
    return @translation_cache[key] if @translation_cache.key?(key)

    uri = URI(TRANSLATION_BASE_URL)
    uri.query = URI.encode_www_form(q: text, langpair: "en|#{target}", mt: 1)
    response = request(uri)
    raise IOError, "MyMemory returned HTTP #{response.code} while translating a verb gloss." unless response.is_a?(Net::HTTPSuccess)

    payload = JSON.parse(response.body)
    translated = if payload['responseStatus'].to_i == 200
                   payload.dig('responseData', 'translatedText')
                 end
    @translation_cache[key] = translated.to_s.empty? ? nil : CGI.unescapeHTML(translated.to_s).strip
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
