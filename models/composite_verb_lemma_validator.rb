# frozen_string_literal: true

require 'json'
require 'net/http'
require 'thread'
require 'uri'
require_relative 'mymemory_verb_meaning_lookup'

# Reads Wiktionary's language/POS categories through its public MediaWiki API.
# The page title must be the candidate itself (redirected inflections are not
# accepted), and the entry must belong to the requested language's verb category.
class WiktionaryVerbLemmaValidator
  SOURCE_ID = 'wiktionary-verb-lemmas'
  ENDPOINT = 'https://en.wiktionary.org/w/api.php'
  USER_AGENT = 'SlovoKlad/1.0 (public dictionary lemma validation)'
  FALLBACK_LANGUAGE_NAMES = {
    'de' => 'German', 'en' => 'English', 'es' => 'Spanish',
    'fr' => 'French', 'he' => 'Hebrew', 'it' => 'Italian',
    'ja' => 'Japanese', 'nl' => 'Dutch', 'pt' => 'Portuguese',
    'ru' => 'Russian', 'tr' => 'Turkish'
  }.freeze

  def initialize(language_name_lookup: WikidataVerbLemmaValidator.new, endpoint: ENDPOINT)
    @language_name_lookup = language_name_lookup
    @endpoint = endpoint
  end

  def usual_verb_lemmas?(language:, candidates:)
    code = language.to_s.strip.downcase
    words = Array(candidates).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    language_name = begin
      @language_name_lookup.language_name_for(code)
    rescue LexicalValidationTemporaryError
      FALLBACK_LANGUAGE_NAMES[code]
    end
    language_name ||= FALLBACK_LANGUAGE_NAMES[code]
    return words.to_h { |word| [word, false] } if language_name.to_s.empty?

    found = {}
    words.reject { |word| word.include?('|') || word.match?(/[\r\n]/) }.each_slice(40) do |batch|
      document = fetch_pages(batch)
      Array(document.dig('query', 'pages')).each do |page|
        title = page['title'].to_s
        next unless batch.any? { |word| word.casecmp?(title) }

        categories = Array(page['categories']).filter_map { |category| category['title'] }
        verb_category = categories.any? do |category|
          category.match?(/\ACategory:#{Regexp.escape(language_name)} verbs?(?:\z|\s)/i)
        end
        wikitext = page.dig('revisions', 0, 'slots', 'main', 'content') ||
                   page.dig('revisions', 0, 'slots', 'main', '*') ||
                   page.dig('revisions', 0, 'content') || ''
        verb_section = has_verb_section?(wikitext, language_name)
        found[title.downcase] = true if verb_category || verb_section
      end
    end

    words.to_h { |word| [word, found.fetch(word.downcase, false)] }
  end

  private

  # Wiktionary category membership is incomplete and inconsistent across
  # languages. Inspect the actual language/POS headings as an independent
  # confirmation path, while requiring an exact language section and a Verb
  # or Verb phrase heading (not merely the existence of the page).
  def has_verb_section?(wikitext, language_name)
    in_language = false
    in_verb = false

    wikitext.to_s.each_line do |line|
      if (match = line.match(/\A==([^=].*?)==\s*\z/))
        in_language = match[1].strip.casecmp?(language_name)
        in_verb = false
      elsif in_language && (match = line.match(/\A===([^=].*?)===\s*\z/))
        pos = match[1].strip.downcase
        in_verb = %w[verb verb\ phrase].include?(pos)
        return true if in_verb
      end
    end

    false
  end

  def fetch_pages(words)
    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(
      'action' => 'query',
      'prop' => 'categories|revisions',
      'cllimit' => 'max',
      'titles' => words.join('|'),
      'rvprop' => 'content',
      'rvslots' => 'main',
      'format' => 'json',
      'formatversion' => '2'
    )
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                               open_timeout: 8, read_timeout: 20) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      if %w[429 500 502 503 504].include?(response.code)
        raise LexicalValidationTemporaryError, "Wiktionary is temporarily unavailable (HTTP #{response.code})."
      end
      raise "Wiktionary API HTTP #{response.code}"
    end
    JSON.parse(response.body)
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise LexicalValidationTemporaryError, "Wiktionary is temporarily unreachable (#{e.class}: #{e.message})."
  rescue JSON::ParserError
    raise LexicalValidationTemporaryError, 'Wiktionary returned an unreadable response.'
  end
end

# Uses the Turkish Language Association's public dictionary search endpoint.
# The endpoint is undocumented; only an exact headword with at least one
# meaning explicitly marked as a verb is accepted.
class TdkTurkishVerbLemmaValidator
  SOURCE_ID = 'tdk-turkish-dictionary'
  ENDPOINT = 'https://sozluk.gov.tr/gts'
  USER_AGENT = 'SlovoKlad/1.0 (Turkish verb lemma validation)'
  DEFAULT_CONCURRENCY = 5

  def initialize(endpoint: ENDPOINT, concurrency: DEFAULT_CONCURRENCY)
    @endpoint = endpoint
    @concurrency = [[concurrency.to_i, 1].max, 5].min
    @cache = {}
    @cache_mutex = Mutex.new
  end

  def usual_verb_lemmas?(language:, candidates:)
    return {} unless language.to_s.downcase == 'tr'

    words = Array(candidates).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    results = {}
    queue = Queue.new
    words.each { |word| queue << word }
    workers = @concurrency.times.map do
      Thread.new do
        loop do
          word = queue.pop(true)
          cached = @cache_mutex.synchronize { @cache[word] }
          results[word] = cached.nil? ? lookup_word(word) : cached
        end
      rescue ThreadError
        # Queue is empty.
      end
    end
    workers.each(&:join)
    words.to_h { |word| [word, results.fetch(word, false)] }
  end

  private

  def lookup_word(word)
    uri = URI(@endpoint)
    uri.query = URI.encode_www_form('ara' => word)
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                               open_timeout: 8, read_timeout: 20) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      if %w[429 500 502 503 504].include?(response.code)
        raise LexicalValidationTemporaryError, "TDK dictionary is temporarily unavailable (HTTP #{response.code})."
      end
      raise "TDK dictionary HTTP #{response.code}"
    end

    entries = JSON.parse(response.body)
    confirmed = Array(entries).any? do |entry|
      next false unless entry['madde'].to_s.casecmp?(word)

      Array(entry['anlamlarListe']).any? { |meaning| meaning['fiil'].to_s == '1' }
    end
    @cache_mutex.synchronize { @cache[word] = confirmed }
    confirmed
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise LexicalValidationTemporaryError, "TDK dictionary is temporarily unreachable (#{e.class}: #{e.message})."
  rescue JSON::ParserError
    raise LexicalValidationTemporaryError, 'TDK dictionary returned an unreadable response.'
  end
end

# Wikidata is the first source; Wiktionary fills gaps in Wikidata's lexeme
# coverage. The TDK dictionary adds an independent verb check for Turkish.
# A candidate is accepted only when one source confirms the exact lemma.
class CompositeVerbLemmaValidator
  def initialize(wikidata: WikidataVerbLemmaValidator.new, wiktionary: nil, tdk: nil)
    @wikidata = wikidata
    @wiktionary = wiktionary || WiktionaryVerbLemmaValidator.new(language_name_lookup: @wikidata)
    @tdk = tdk || TdkTurkishVerbLemmaValidator.new
  end

  def usual_verb_lemma?(language:, candidate:)
    usual_verb_lemmas?(language: language, candidates: [candidate])[candidate]
  end

  # Returns candidate => [source_id, ...] for positive matches.
  def usual_verb_lemmas?(language:, candidates:)
    words = Array(candidates).map(&:to_s).uniq
    confirmed = {}
    wikidata_error = nil
    wiktionary_error = nil
    tdk_error = nil
    begin
      wikidata_results = @wikidata.usual_verb_lemmas?(language: language, candidates: words)
      words.each do |word|
        confirmed[word] = [WikidataVerbLemmaValidator::SOURCE_ID] if wikidata_results[word]
      end
    rescue LexicalValidationTemporaryError => e
      # A temporary outage in the first source must not prevent a second,
      # independent source from confirming a candidate.
      wikidata_error = e
    end

    remaining = words.reject { |word| confirmed.key?(word) }
    unless remaining.empty?
      begin
        wiktionary_results = @wiktionary.usual_verb_lemmas?(language: language, candidates: remaining)
        remaining.each do |word|
          confirmed[word] = [WiktionaryVerbLemmaValidator::SOURCE_ID] if wiktionary_results[word]
        end
      rescue LexicalValidationTemporaryError => e
        wiktionary_error = e
      end
    end

    # TDK is an additional independent source for Turkish target lemmas.
    remaining = words.reject { |word| confirmed.key?(word) }
    if language.to_s.downcase == 'tr' && remaining.any?
      begin
        tdk_results = @tdk.usual_verb_lemmas?(language: language, candidates: remaining)
        remaining.each do |word|
          confirmed[word] = [TdkTurkishVerbLemmaValidator::SOURCE_ID] if tdk_results[word]
        end
      rescue LexicalValidationTemporaryError => e
        tdk_error = e
      end
    end

    # An unavailable source means an unconfirmed candidate is unknown, not
    # invalid. Preserve that distinction so the CLI can retry later.
    if confirmed.length < words.length
      raise wikidata_error if wikidata_error
      raise wiktionary_error if wiktionary_error
      raise tdk_error if tdk_error
    end

    confirmed
  end
end
