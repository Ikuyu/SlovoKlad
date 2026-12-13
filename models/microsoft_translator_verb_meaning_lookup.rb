# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'json'
require 'net/http'
require 'timeout'
require 'uri'

# Online Microsoft translation followed by a Wikidata lexical-lemma check.
# No source-form validation or alternate translation provider is used.
class MicrosoftTranslatorVerbMeaningLookup
  MICROSOFT_SOURCE_ID = 'microsoft-translator-v3'
  WIKIDATA_SOURCE_ID = 'wikidata-verb-lemmas'

  class ConfigurationError < StandardError; end

  def initialize(api_key: ENV['MS_TRANSLATOR_KEY'], region: ENV['MS_TRANSLATOR_REGION'],
                 endpoint: 'https://api.cognitive.microsofttranslator.com',
                 validator: WikidataVerbLemmaValidator.new,
                 cache_path: File.join(Dir.home, '.cache', 'slovoklad', 'verb_meanings.json'))
    raise ConfigurationError, 'Set MS_TRANSLATOR_KEY to your Azure Translator key.' if api_key.to_s.strip.empty?

    @api_key = api_key.to_s.strip
    @region = region.to_s.strip
    @endpoint = endpoint.to_s.sub(%r{/+\z}, '')
    @validator = validator
    @cache_path = cache_path
    @cache = load_cache
    @last_error = nil
  end

  attr_reader :last_error

  def lookup(language:, lemma:, target_language:)
    source_language = language.to_s.strip.downcase
    target = target_language.to_s.strip.downcase
    source_text = lemma.to_s.strip
    raise ArgumentError, 'Source and target language codes must be 2 or 3 letters.' unless
      source_language.match?(/\A[a-z]{2,3}\z/) && target.match?(/\A[a-z]{2,3}\z/)
    return nil if source_text.empty?

    @last_error = nil
    translated = cached_translation(source_language, source_text, target)
    translated ||= translate(source_language, source_text, target)
    return nil if translated.to_s.strip.empty?

    validation_key = cache_key('target-verb-lemma', target, translated)
    unless @cache[validation_key] == true
      unless @validator.usual_verb_lemma?(language: target, candidate: translated)
        @last_error = 'Microsoft returned a translation that is not confirmed as a usual verb lemma in the target language.'
        return nil
      end
      @cache[validation_key] = true
      save_cache
    end

    {
      meaning: translated,
      source_ids: [MICROSOFT_SOURCE_ID, WIKIDATA_SOURCE_ID]
    }
  rescue StandardError => e
    @last_error = e.message
    nil
  end

  def sources_for(source_ids)
    sources = {
      MICROSOFT_SOURCE_ID => {
        'id' => MICROSOFT_SOURCE_ID,
        'name' => 'Microsoft Translator Text API v3',
        'provider' => 'Microsoft',
        'url' => 'https://learn.microsoft.com/azure/ai-services/translator/text-translation/reference/v3/translate'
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
    uri = URI("#{@endpoint}/translate")
    uri.query = URI.encode_www_form('api-version' => '3.0', 'from' => source_language, 'to' => target_language)
    request = Net::HTTP::Post.new(uri)
    request['Ocp-Apim-Subscription-Key'] = @api_key
    request['Ocp-Apim-Subscription-Region'] = @region unless @region.empty?
    request['Content-Type'] = 'application/json; charset=UTF-8'
    request.body = JSON.generate([{ Text: source_text }])

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 20) do |http|
      http.request(request)
    end
    raise "Microsoft Translator HTTP #{response.code}: #{response.body.to_s[0, 300]}" unless response.is_a?(Net::HTTPSuccess)

    document = JSON.parse(response.body)
    translated = document.dig(0, 'translations', 0, 'text').to_s.strip
    return nil if translated.empty?

    @cache[cache_key('translation', source_language, source_text, target_language)] = translated
    save_cache
    translated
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

# Confirms that the translated string is used as the target language's
# dictionary lemma for a verb. This follows each language's lexicographic
# convention instead of assuming every language uses an infinitive form.
class WikidataVerbLemmaValidator
  ENDPOINT = 'https://query.wikidata.org/sparql'
  USER_AGENT = 'SlovoKlad/1.0 (verb meaning validation)'

  def initialize(endpoint: ENDPOINT)
    @endpoint = endpoint
  end

  def usual_verb_lemma?(language:, candidate:)
    code = language.to_s.strip.downcase
    word = candidate.to_s.strip
    return false unless code.match?(/\A[a-z]{2,3}\z/) && !word.empty?

    query = <<~SPARQL
      PREFIX wd: <http://www.wikidata.org/entity/>\n      PREFIX wdt: <http://www.wikidata.org/prop/direct/>\n      PREFIX wikibase: <http://wikiba.se/ontology#>\n      PREFIX dct: <http://purl.org/dc/terms/>\n      SELECT ?lexeme WHERE {
        ?lexeme dct:language ?language ;
                wikibase:lexicalCategory wd:Q24905 ;
                wikibase:lemma ?lemma .
        ?language (wdt:P218|wdt:P219) #{JSON.generate(code)} .
        FILTER(LCASE(STR(?lemma)) = LCASE(#{JSON.generate(word)}))
      }
      LIMIT 1
    SPARQL

    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(query: query, format: 'json')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/sparql-results+json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 20) do |http|
      http.request(request)
    end
    raise "Wikidata query HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body).dig('results', 'bindings').to_a.any?
  end
end
