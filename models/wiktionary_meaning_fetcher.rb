# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'

# Looks up verb meanings in Kaikki's machine-readable Wiktionary data.
# If the source entry has no target-language translation, English glosses are
# used as dictionary keys in the English Wiktionary edition. No MT service,
# API key, paid endpoint, or external translation runtime is required.
class WiktionaryMeaningFetcher
  KAIKKI_BASE_URL = 'https://kaikki.org/dictionary'.freeze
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
  end

  def validate_meaning_language!(meaning_language)
    code = normalize_code(meaning_language)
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
      verbs = entries.select { |entry| entry['pos'].to_s.casecmp?('verb') }
      next if verbs.empty?

      candidates = direct_translations(verbs, target)
      meaning = candidates.find { |candidate| target_verb?(candidate, target) }
      meaning ||= english_bridge_meaning(verbs, target) unless meaning || target == 'en'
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
    raise IOError, "Kaikki returned HTTP #{response.code} for #{word.inspect} (#{language})." unless response.is_a?(Net::HTTPSuccess)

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

  # Wiktionary entries commonly gloss a verb as "to <English infinitive>".
  # Use that English lemma to retrieve Wiktionary's own target-language
  # translations, rather than machine-translating the gloss.
  def english_bridge_meaning(source_entries, target)
    english_glosses(source_entries).each do |gloss|
      english_entries = dictionary_entries(gloss, 'en')
      candidates = direct_translations(english_entries, target)
      accepted = candidates.find { |candidate| target_verb?(candidate, target) }
      return accepted if accepted
    end
    nil
  end

  def english_glosses(entries)
    entries.flat_map do |entry|
      Array(entry['senses']).flat_map do |sense|
        Array(sense['glosses']).map do |gloss|
          gloss.to_s.strip.sub(/\Ato\s+/i, '')
        end
      end
    end.reject(&:empty?).uniq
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
