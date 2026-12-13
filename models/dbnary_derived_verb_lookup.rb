# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require 'digest'
require 'fileutils'

# Looks up explicitly documented derivational relations in DBnary.
# It does not infer words from spelling and does not depend on Wikidata.
class DBnaryDerivedVerbLookup
  SOURCE_ID = 'dbnary-derived-lexeme'
  VERB_SOURCE_ID = 'dbnary-verb-lemmas'
  ENDPOINT = 'https://kaiko.getalp.org/sparql'
  USER_AGENT = 'SlovoKlad/1.0 (DBnary lexical derivation lookup)'

  PREFIXES = <<~SPARQL.freeze
    PREFIX dbnary: <http://kaiko.getalp.org/dbnary#>
    PREFIX ontolex: <http://www.w3.org/ns/lemon/ontolex#>
    PREFIX lexinfo: <http://www.lexinfo.net/ontology/2.0/lexinfo#>
    PREFIX lime: <http://www.w3.org/ns/lemon/lime#>
  SPARQL

  def initialize(endpoint: ENDPOINT,
                 cache_path: File.join(Dir.home, '.cache', 'slovoklad', 'dbnary_derivations.json'))
    @endpoint = endpoint
    @cache_path = cache_path
    @cache = load_cache
  end


  # Confirms exact canonical verb lemmas from DBnary's structured lexical
  # entries. Positive matches are cached; negative results are deliberately
  # rechecked later so newly published dictionary data can become visible.
  def usual_verb_lemmas?(language:, candidates:)
    code = language.to_s.strip.downcase
    words = Array(candidates).map(&:to_s).reject { |word| word.strip.empty? }.uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    found = {}
    missing = words.reject { |word| @cache[cache_key("verb-pos-v2:#{code}", word)] == true }
    missing.each_slice(20) do |batch|
      fetch_verb_batch(code, batch).each do |word|
        @cache[cache_key("verb-pos-v2:#{code}", word)] = true
        found[word] = true
      end
    end
    save_cache if missing.any? && found.any?
    words.to_h { |word| [word, found[word] || (@cache[cache_key("verb-pos-v2:#{code}", word)] == true)] }
  end

  def fetch_verb_batch(code, words)
    values = words.map { |word| %("#{escape_literal(word)}"@#{code}) }.join(' ')
    query = PREFIXES + <<~SPARQL
      SELECT DISTINCT ?verbForm
      WHERE {
        GRAPH ?graph {
          VALUES ?verbForm { #{values} }
          ?verbEntry a ontolex:LexicalEntry ;
                     lime:language "#{code}" ;
                     lexinfo:partOfSpeech lexinfo:verb ;
                     ontolex:canonicalForm/ontolex:writtenRep ?verbForm .
        }
        FILTER(STRSTARTS(STR(?graph), "http://kaiko.getalp.org/dbnary/"))
      }
      LIMIT 500
    SPARQL
    uri = URI(@endpoint)
    uri.query = URI.encode_www_form('query' => query, 'format' => 'application/sparql-results+json')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/sparql-results+json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 25) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      raise LexicalValidationTemporaryError, "DBnary is temporarily unavailable (HTTP #{response.code})."
    end
    bindings = JSON.parse(response.body).dig('results', 'bindings') || []
    bindings.filter_map do |binding|
      word = binding.dig('verbForm', 'value').to_s
      word if words.include?(word)
    end.uniq
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise LexicalValidationTemporaryError, "DBnary is temporarily unreachable (#{e.class}: #{e.message})."
  rescue JSON::ParserError
    raise LexicalValidationTemporaryError, 'DBnary returned unreadable lexical data.'
  end

  # Resolves explicitly recorded inflected verb forms through DBnary morphology.
  # The form must be attached to a verb entry; spelling-based guessing is never used.
  def resolve_verb_lemmas(language:, candidates:)
    code = language.to_s.strip.downcase
    words = Array(candidates).map(&:to_s).reject { |word| word.strip.empty? }.uniq
    return {} unless code.match?(/\\A[a-z]{2,3}\\z/) && words.any?

    words.each_slice(20).each_with_object({}) do |batch, results|
      resolve_form_batch(code, batch).each { |form, lemma| results[form] = lemma }
    end
  end

  def resolve_form_batch(code, words)
    values = words.map { |word| %("#{escape_literal(word)}"@#{code}) }.join(' ')
    query = PREFIXES + <<~SPARQL
      SELECT DISTINCT ?verbForm ?lemmaForm
      WHERE {
        GRAPH ?graph {
          VALUES ?verbForm { #{values} }
          ?verbEntry a ontolex:LexicalEntry ;
                     lime:language "#{code}" ;
                     lexinfo:partOfSpeech lexinfo:verb ;
                     ontolex:canonicalForm/ontolex:writtenRep ?lemmaForm ;
                     ontolex:otherForm/ontolex:writtenRep ?verbForm .
        }
        FILTER(STRSTARTS(STR(?graph), "http://kaiko.getalp.org/dbnary/"))
      }
      LIMIT 500
    SPARQL
    uri = URI(@endpoint)
    uri.query = URI.encode_www_form('query' => query, 'format' => 'application/sparql-results+json')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/sparql-results+json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 25) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      raise LexicalValidationTemporaryError, "DBnary is temporarily unavailable (HTTP #{response.code})."
    end
    bindings = JSON.parse(response.body).dig('results', 'bindings') || []
    bindings.each_with_object({}) do |binding, result|
      form = binding.dig('verbForm', 'value').to_s
      lemma = binding.dig('lemmaForm', 'value').to_s
      result[form] = lemma if words.include?(form) && !lemma.empty?
    end
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise LexicalValidationTemporaryError, "DBnary is temporarily unreachable (#{e.class}: #{e.message})."
  rescue JSON::ParserError
    raise LexicalValidationTemporaryError, 'DBnary returned unreadable lexical data.'
  end

  def derived_verb_lemmas(language:, nouns:)
    code = language.to_s.strip.downcase
    words = Array(nouns).map(&:to_s).reject { |word| word.strip.empty? }.uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    results = {}
    missing = words.reject { |word| @cache.key?(cache_key("derived-v2:#{code}", word)) }
    missing.each_slice(20) do |batch|
      fetch_batch(code, batch).each do |noun, candidates|
        @cache[cache_key("derived-v2:#{code}", noun)] = candidates
        results[noun] = candidates
      end
      batch.each { |noun| @cache[cache_key("derived-v2:#{code}", noun)] ||= [] }
    end
    save_cache unless missing.empty?
    words.each { |noun| results[noun] ||= @cache[cache_key("derived-v2:#{code}", noun)] || [] }
    results
  end

  private

  def fetch_batch(code, nouns)
    values = nouns.map { |noun| %("#{escape_literal(noun)}"@#{code}) }.join(' ')
    query = PREFIXES + <<~SPARQL
      SELECT DISTINCT ?nounForm ?verbForm
      WHERE {
        GRAPH ?graph {
          VALUES ?nounForm { #{values} }
          ?nounPage dbnary:describes ?nounEntry .
          ?nounEntry lime:language "#{code}" ;
                     ontolex:canonicalForm/ontolex:writtenRep ?nounForm .
          ?verbPage dbnary:describes ?verbEntry .
          ?verbEntry lime:language "#{code}" ;
                     lexinfo:partOfSpeech lexinfo:verb ;
                     ontolex:canonicalForm/ontolex:writtenRep ?verbForm .
          # Wiktionary derivations are represented between pages, entries,
          # or senses. In particular, DBnary commonly stores the target noun
          # page as derivedFrom the source verb lexical entry.
          {
            ?nounPage dbnary:derivedFrom ?verbPage .
          } UNION {
            ?verbPage dbnary:derivedFrom ?nounPage .
          } UNION {
            ?nounPage dbnary:derivedFrom ?verbEntry .
          } UNION {
            ?verbEntry dbnary:derivedFrom ?nounPage .
          } UNION {
            ?nounEntry dbnary:derivedFrom ?verbEntry .
          } UNION {
            ?verbEntry dbnary:derivedFrom ?nounEntry .
          }
        }
        FILTER(STRSTARTS(STR(?graph), "http://kaiko.getalp.org/dbnary/"))
      }
      LIMIT 500
    SPARQL
    uri = URI(@endpoint)
    uri.query = URI.encode_www_form('query' => query, 'format' => 'application/sparql-results+json')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/sparql-results+json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 25) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      raise LexicalValidationTemporaryError, "DBnary is temporarily unavailable (HTTP #{response.code})."
    end

    bindings = JSON.parse(response.body).dig('results', 'bindings') || []
    output = Hash.new { |hash, noun| hash[noun] = [] }
    bindings.each do |binding|
      noun = binding.dig('nounForm', 'value').to_s
      verb = binding.dig('verbForm', 'value').to_s
      next unless nouns.include?(noun) && !verb.empty?

      output[noun] << verb
    end
    output.transform_values { |candidates| candidates.uniq }
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise LexicalValidationTemporaryError, "DBnary is temporarily unreachable (#{e.class}: #{e.message})."
  rescue JSON::ParserError
    raise LexicalValidationTemporaryError, 'DBnary returned unreadable lexical data.'
  end

  def escape_literal(value)
    value.gsub('\\', '\\\\').gsub('"', '\\"').gsub("\n", '\\n').gsub("\r", '\\r')
  end

  def cache_key(code, word)
    Digest::SHA256.hexdigest([code, word].join("\0"))
  end

  def load_cache
    return {} unless File.file?(@cache_path)

    JSON.parse(File.read(@cache_path))
  rescue JSON::ParserError, SystemCallError
    {}
  end

  def save_cache
    FileUtils.mkdir_p(File.dirname(@cache_path))
    temporary = "#{@cache_path}.tmp"
    File.write(temporary, JSON.pretty_generate(@cache))
    File.rename(temporary, @cache_path)
  rescue SystemCallError
    nil
  end
end
