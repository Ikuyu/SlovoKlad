# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'json'
require 'net/http'
require 'uri'

# Anonymous MyMemory translation provider. Raw candidates can be passed through
# the shared composite lemma validator used by the Google provider.
class MyMemoryVerbMeaningLookup
  MYMEMORY_SOURCE_ID = 'mymemory-translation-api'
  WIKIDATA_SOURCE_ID = 'wikidata-verb-lemmas'
  ENDPOINT = 'https://api.mymemory.translated.net/get'

  def initialize(endpoint: ENDPOINT, validator: WikidataVerbLemmaValidator.new,
                 cache_path: File.join(Dir.home, '.cache', 'slovoklad', 'verb_meanings.json'))
    @endpoint = endpoint
    @validator = validator
    @cache_path = cache_path
    @cache = load_cache
    @last_error = nil
    @provider_mutex = Mutex.new
    @provider_blocked = false
    @provider_block_reason = nil
  end

  attr_reader :last_error

  # Return a raw candidate; the caller applies the shared language-neutral
  # lemma validator so fallback providers follow the same acceptance rules.
  def translate_only(language:, lemma:, target_language:)
    source_language = language.to_s.strip.downcase
    target = target_language.to_s.strip.downcase
    source_text = lemma.to_s
    raise ArgumentError, 'Source and target language codes must be 2 or 3 letters.' unless
      source_language.match?(/\A[a-z]{2,3}\z/) && target.match?(/\A[a-z]{2,3}\z/)
    return { error: 'Empty source form.' } if source_text.strip.empty?

    @last_error = nil
    raise 'MyMemory source form exceeds the 500-byte API limit.' if source_text.bytesize > 500

    translated = cached_translation(source_language, source_text, target)
    if translated.nil? && provider_blocked?
      return { error: provider_block_reason, retryable: true }
    end
    translated ||= translate(source_language, source_text, target)
    { candidate: translated, source_id: MYMEMORY_SOURCE_ID }
  rescue LexicalValidationTemporaryError => e
    @last_error = e.message
    { error: e.message, retryable: true }
  rescue Timeout::Error, SocketError, SystemCallError => e
    @last_error = "MyMemory is temporarily unreachable (#{e.class}: #{e.message})."
    { error: @last_error, retryable: true }
  rescue StandardError => e
    @last_error = e.message
    { error: e.message }
  end

  def provider_blocked?
    @provider_mutex.synchronize { @provider_blocked }
  end

  def provider_block_reason
    @provider_mutex.synchronize { @provider_block_reason }
  end

  def lookup(language:, lemma:, target_language:)
    source_language = language.to_s.strip.downcase
    target = target_language.to_s.strip.downcase
    source_text = lemma.to_s.strip
    raise ArgumentError, 'Source and target language codes must be 2 or 3 letters.' unless
      source_language.match?(/\A[a-z]{2,3}\z/) && target.match?(/\A[a-z]{2,3}\z/)
    return nil if source_text.empty?

    @last_error = nil
    raise 'MyMemory source form exceeds the 500-byte API limit.' if source_text.bytesize > 500

    translated = cached_translation(source_language, source_text, target)
    translated ||= translate(source_language, source_text, target)
    return nil if translated.to_s.strip.empty?

    validation_key = cache_key('target-verb-lemma', target, translated)
    unless @cache[validation_key] == true
      unless @validator.usual_verb_lemma?(language: target, candidate: translated)
        @last_error = 'MyMemory returned a translation that is not confirmed as a usual verb lemma in the target language.'
        return nil
      end
      @cache[validation_key] = true
      save_cache
    end

    {
      meaning: translated,
      source_ids: [MYMEMORY_SOURCE_ID, WIKIDATA_SOURCE_ID]
    }
  rescue StandardError => e
    @last_error = e.message
    nil
  end

  def sources_for(source_ids)
    sources = {
      MYMEMORY_SOURCE_ID => {
        'id' => MYMEMORY_SOURCE_ID,
        'name' => 'MyMemory Translation API',
        'provider' => 'Translated',
        'url' => 'https://mymemory.translated.net/doc/spec.php'
      },
      WIKIDATA_SOURCE_ID => {
        'id' => WIKIDATA_SOURCE_ID,
        'name' => 'Wikidata Lexemes',
        'provider' => 'Wikidata',
        'url' => 'https://www.wikidata.org/wiki/Wikidata:Lexicographical_data/Documentation'
      }
    }
    Array(source_ids).filter_map { |source_id| sources[source_id] }
  end

  private

  def cached_translation(source_language, source_text, target_language)
    @cache[cache_key('translation', source_language, source_text, target_language)]
  end

  def translate(source_language, source_text, target_language)
    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(
      'q' => source_text,
      'langpair' => "#{source_language}|#{target_language}",
      'mt' => '1'
    )
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/json'
    request['User-Agent'] = 'SlovoKlad/1.0 (anonymous MyMemory API client)'

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 20) do |http|
      http.request(request)
    end
    unless response.is_a?(Net::HTTPSuccess)
      if %w[429 500 502 503 504].include?(response.code)
        reason = "MyMemory is temporarily unavailable (HTTP #{response.code}); remaining words will be retried later."
        block_provider!(reason) if response.code == '429'
        raise LexicalValidationTemporaryError, reason
      end
      raise "MyMemory HTTP #{response.code}: #{response.body.to_s[0, 300]}"
    end

    document = JSON.parse(response.body)
    status = document['responseStatus'].to_i
    details = [document['responseDetails'], document['quotaFinished']].compact.map(&:to_s).join(' ')
    if status == 429 || details.match?(/quota|limit exceeded|too many requests|used all available|free requests/i)
      reason = 'MyMemory anonymous translation quota is currently exhausted; remaining words will be retried later.'
      block_provider!(reason)
      raise LexicalValidationTemporaryError, reason
    end
    unless status == 200
      detail = document.dig('responseDetails').to_s
      raise "MyMemory translation failed (status #{status}): #{detail[0, 200]}"
    end

    translated = document.dig('responseData', 'translatedText').to_s.strip
    raise 'MyMemory returned an empty translation.' if translated.empty?
    @cache[cache_key('translation', source_language, source_text, target_language)] = translated
    save_cache
    translated
  end

  def block_provider!(reason)
    @provider_mutex.synchronize do
      @provider_blocked = true
      @provider_block_reason ||= reason
    end
  end

  def cache_key(*parts)
    Digest::SHA256.hexdigest(parts.join("\0"))
  end

  def load_cache
    return {} unless File.file?(@cache_path)

    JSON.parse(File.read(@cache_path, encoding: 'UTF-8'))
  rescue JSON::ParserError, SystemCallError
    {}
  end

  def save_cache
    FileUtils.mkdir_p(File.dirname(@cache_path))
    temporary_path = "#{@cache_path}.tmp"
    File.write(temporary_path, JSON.pretty_generate(@cache), encoding: 'UTF-8')
    File.rename(temporary_path, @cache_path)
  rescue SystemCallError
    # Caching is best-effort; it must never prevent a successful lookup.
    nil
  end
end

# Raised when an online lexical source is temporarily unavailable. This is not
# evidence that the candidate is invalid; callers can safely retry later.
class LexicalValidationTemporaryError < StandardError; end
class WikidataTemporaryError < LexicalValidationTemporaryError; end

# Confirms that the translated string is used as the target language's
# dictionary lemma for a verb. This follows each language's lexicographic
# convention instead of assuming every language uses an infinitive form.
class WikidataVerbLemmaValidator
  SOURCE_ID = 'wikidata-verb-lemmas'
  ENDPOINT = 'https://query.wikidata.org/sparql'
  USER_AGENT = 'SlovoKlad/1.0 (verb meaning validation)'

  def initialize(endpoint: ENDPOINT)
    @endpoint = endpoint
    @language_name_cache = {}
    @language_code_cache = {}
  end

  # Resolve an ISO language code to its English Wiktionary section/category name.
  # This is cached per process and is only needed when Wikidata lacks a lexeme.
  def language_name_for(language)
    code = language.to_s.strip.downcase
    return @language_name_cache[code] if @language_name_cache.key?(code)
    return nil unless code.match?(/\A[a-z]{2,3}\z/)

    query = <<~SPARQL
      PREFIX wdt: <http://www.wikidata.org/prop/direct/>
      PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
      SELECT ?label WHERE {
        ?language (wdt:P218|wdt:P219|wdt:P220) #{JSON.generate(code)} ;
                  rdfs:label ?label .
        FILTER(LANG(?label) = "en")
      }
      LIMIT 1
    SPARQL
    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(query: query, format: 'json')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/sparql-results+json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 20) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      if %w[429 500 502 503 504].include?(response.code)
        raise WikidataTemporaryError, "Wikidata is temporarily unavailable while resolving language code #{code} (HTTP #{response.code})."
      end
      raise "Wikidata language lookup HTTP #{response.code}"
    end
    label = JSON.parse(response.body).dig('results', 'bindings').to_a.first&.dig('label', 'value')
    @language_name_cache[code] = label
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise WikidataTemporaryError, "Wikidata is temporarily unreachable while resolving language code #{code} (#{e.class}: #{e.message})."
  end

  # Return every ISO 639 identifier recorded for the same Wikidata language.
  # Wiktionary templates may use a different ISO form than the table's code.
  def language_codes_for(language)
    code = language.to_s.strip.downcase
    return @language_code_cache[code] if @language_code_cache.key?(code)
    return [code] unless code.match?(/\A[a-z]{2,3}\z/)

    query = <<~SPARQL
      PREFIX wdt: <http://www.wikidata.org/prop/direct/>
      SELECT DISTINCT ?code WHERE {
        ?language (wdt:P218|wdt:P219|wdt:P220) #{JSON.generate(code)} ;
                  (wdt:P218|wdt:P219|wdt:P220) ?code .
      }
    SPARQL
    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(query: query, format: 'json')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/sparql-results+json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 20) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      if %w[429 500 502 503 504].include?(response.code)
        raise WikidataTemporaryError, "Wikidata is temporarily unavailable while resolving ISO aliases for #{code} (HTTP #{response.code})."
      end
      raise "Wikidata ISO alias lookup HTTP #{response.code}"
    end
    aliases = JSON.parse(response.body).dig('results', 'bindings').to_a.filter_map do |binding|
      binding.dig('code', 'value')
    end
    @language_code_cache[code] = (aliases + [code]).map(&:downcase).uniq
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise WikidataTemporaryError, "Wikidata is temporarily unreachable while resolving ISO aliases for #{code} (#{e.class}: #{e.message})."
  end

  def usual_verb_lemma?(language:, candidate:)
    usual_verb_lemmas?(language: language, candidates: [candidate])[candidate] == true
  end

  # Bound SPARQL request size for large translation batches. Every chunk uses
  # the same language-neutral lemma and verb-category query.
  BATCH_SIZE = 25

  def usual_verb_lemmas?(language:, candidates:)
    code = language.to_s.strip.downcase
    words = Array(candidates).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    words.each_slice(BATCH_SIZE).each_with_object({}) do |batch, results|
      results.merge!(query_verb_lemmas(code, batch))
    end
  end

  # Find target-language verbs explicitly recorded as derived from a noun lexeme.
  # The direction is important: the verb lexeme points to its source noun via P5191.
  def derived_verb_lemmas(language:, nouns:)
    code = language.to_s.strip.downcase
    words = Array(nouns).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} unless code.match?(/\\A[a-z]{2,3}\\z/) && words.any?

    words.each_slice(BATCH_SIZE).each_with_object({}) do |batch, results|
      results.merge!(query_derived_verb_lemmas(code, batch))
    end
  end

  def query_derived_verb_lemmas(code, nouns)
    values = nouns.map { |word| JSON.generate(word) }.join(' ')
    query = <<~SPARQL
      PREFIX wd: <http://www.wikidata.org/entity/>
      PREFIX wdt: <http://www.wikidata.org/prop/direct/>
      PREFIX wikibase: <http://wikiba.se/ontology#>
      PREFIX dct: <http://purl.org/dc/terms/>
      SELECT DISTINCT ?noun ?verb WHERE {
        VALUES ?noun { #{values} }
        ?nounLexeme dct:language ?language ;
                    wikibase:lexicalCategory wd:Q1084 ;
                    wikibase:lemma ?noun .
        ?verbLexeme dct:language ?language ;
                    wikibase:lexicalCategory wd:Q24905 ;
                    wikibase:lemma ?verb ;
                    wdt:P5191 ?nounLexeme .
        ?language (wdt:P218|wdt:P219|wdt:P220) #{JSON.generate(code)} .
        FILTER(LCASE(STR(?noun)) IN (#{nouns.map { |word| "LCASE(#{JSON.generate(word)})" }.join(', ')}))
      }
    SPARQL

    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(query: query, format: 'json')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/sparql-results+json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                               open_timeout: 8, read_timeout: 20) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      if %w[429 500 502 503 504].include?(response.code)
        raise WikidataTemporaryError, "Wikidata derivation lookup is temporarily unavailable (HTTP #{response.code})."
      end
      raise "Wikidata derivation query HTTP #{response.code}"
    end

    bindings = JSON.parse(response.body).dig('results', 'bindings').to_a
    result = nouns.to_h { |noun| [noun, []] }
    bindings.each do |binding|
      noun = binding.dig('noun', 'value')
      verb = binding.dig('verb', 'value')
      next unless noun && verb

      key = nouns.find { |word| word.casecmp?(noun) }
      result[key] << verb if key
    end
    result.transform_values(&:uniq)
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise WikidataTemporaryError, "Wikidata derivation lookup is temporarily unreachable (#{e.class}: #{e.message})."
  end

  def query_verb_lemmas(code, words)
    values = words.map { |word| JSON.generate(word) }.join(' ')
    query = <<~SPARQL
      PREFIX wd: <http://www.wikidata.org/entity/>
      PREFIX wdt: <http://www.wikidata.org/prop/direct/>
      PREFIX wikibase: <http://wikiba.se/ontology#>
      PREFIX dct: <http://purl.org/dc/terms/>
      SELECT DISTINCT ?candidate WHERE {
        VALUES ?candidate { #{values} }
        ?lexeme dct:language ?language ;
                wikibase:lexicalCategory wd:Q24905 ;
                wikibase:lemma ?lemma .
        ?language (wdt:P218|wdt:P219|wdt:P220) #{JSON.generate(code)} .
        FILTER(LCASE(STR(?lemma)) = LCASE(STR(?candidate)))
      }
    SPARQL

    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(query: query, format: 'json')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/sparql-results+json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                               open_timeout: 8, read_timeout: 20) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      if %w[429 500 502 503 504].include?(response.code)
        raise WikidataTemporaryError, "Wikidata is temporarily unavailable (HTTP #{response.code}). Retry these words later."
      end
      raise "Wikidata query HTTP #{response.code}"
    end

    found = JSON.parse(response.body).dig('results', 'bindings').to_a.filter_map do |binding|
      binding.dig('candidate', 'value')
    end
    found_lookup = found.to_h { |word| [word.downcase, true] }
    words.to_h { |word| [word, found_lookup.fetch(word.downcase, false)] }
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise WikidataTemporaryError, "Wikidata is temporarily unreachable (#{e.class}: #{e.message}). Retry these words later."
  end
end
