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
        is_inflected_verb_form = extract_verb_form_lemmas(wikitext, code).any?
        found[title.downcase] = true if (verb_category || verb_section) && !is_inflected_verb_form
      end
    end

    words.to_h { |word| [word, found.fetch(word.downcase, false)] }
  end

  # Resolves a non-lemma verb form through Wiktionary's form-of templates.
  # Only explicitly verbal form templates are considered; a noun/adjective
  # inflection is never promoted to a verb merely because it links to a lemma.
  def resolve_verb_lemmas(language:, candidates:)
    code = language.to_s.strip.downcase
    words = Array(candidates).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    pages = fetch_page_records(words)
    proposed = {}
    pages.each do |title, wikitext|
      next unless words.any? { |word| word.casecmp?(title) }

      extract_verb_form_lemmas(wikitext, code).each do |lemma|
        proposed[title] ||= lemma
      end
    end

    proposed
  end

  private

  def extract_verb_form_lemmas(wikitext, language_code)
    wikitext.to_s.scan(/\\{\\{\\s*(verb form of|inflection of)\\s*\\|([^{}]+)\\}\\}/i).filter_map do |template, arguments|
      positional = []
      named = {}
      arguments.split('|').each do |argument|
        if (match = argument.match(/\\A\\s*([a-z_]+)\\s*=\\s*(.*?)\\s*\\z/i))
          named[match[1].downcase] = match[2]
        else
          positional << argument.strip
        end
      end

      # Wiktionary's documented positional form is |1=language|2=lemma.
      # The deprecated |lang= form shifts the positional lemma to |1.
      template_language = named['1'] || named['lang'] || positional.shift
      lemma = named['2'] || named['lemma'] || positional.shift
      next if template_language.to_s.downcase != language_code || lemma.to_s.empty?

      if template.downcase == 'inflection of'
        pos = named['p'] || named['pos']
        next unless %w[v vb verb].include?(pos.to_s.downcase)
      end

      lemma = lemma.to_s.strip
      lemma = lemma.sub(/\\A\\[\\[/, '').sub(/\\|.*\\z/, '').sub(/\\]\\]\\z/, '').strip
      lemma unless lemma.empty? || lemma.include?(',')
    end.uniq
  end

  def fetch_page_records(words)
    records = {}
    words.reject { |word| word.include?('|') || word.match?(/[\r\n]/) }.each_slice(40) do |batch|
      document = fetch_pages(batch)
      Array(document.dig('query', 'pages')).each do |page|
        title = page['title'].to_s
        wikitext = page.dig('revisions', 0, 'slots', 'main', 'content') ||
                   page.dig('revisions', 0, 'slots', 'main', '*') ||
                   page.dig('revisions', 0, 'content') || ''
        records[title] = wikitext
      end
    end
    records
  end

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

class LexicalValidationPartialResult < Hash
  attr_reader :retryable_error

  def initialize(values = {}, retryable_error: nil)
    super()
    update(values)
    @retryable_error = retryable_error
  end
end

# Wikidata Lexemes and Wiktionary are queried through one language-neutral
# validation interface. A candidate is accepted only when a source confirms
# the requested language and verb part of speech.
class CompositeVerbLemmaValidator
  def initialize(wikidata: WikidataVerbLemmaValidator.new, wiktionary: nil)
    @wikidata = wikidata
    @wiktionary = wiktionary || WiktionaryVerbLemmaValidator.new(language_name_lookup: @wikidata)
  end

  def usual_verb_lemma?(language:, candidate:)
    usual_verb_lemmas?(language: language, candidates: [candidate])[candidate]
  end

  # Returns candidate => { lemma:, source_ids: } for both exact lemmas
  # and dictionary-confirmed inflected forms.
  def resolve_verb_lemmas(language:, candidates:)
    words = Array(candidates).map(&:to_s).uniq
    resolved = {}
    exact = usual_verb_lemmas?(language: language, candidates: words)
    exact.each do |word, source_ids|
      resolved[word] = { lemma: word, source_ids: source_ids }
    end

    remaining = words.reject { |word| resolved.key?(word) }
    unless remaining.empty?
      if @wiktionary.respond_to?(:resolve_verb_lemmas)
        begin
          inflected = @wiktionary.resolve_verb_lemmas(language: language, candidates: remaining)
          lemmas = inflected.values.uniq
          lemma_confirmations = usual_verb_lemmas?(language: language, candidates: lemmas)
          inflected.each do |form, lemma|
            source_ids = lemma_confirmations[lemma]
            next unless source_ids

            resolved[form] = { lemma: lemma, source_ids: source_ids }
          end
        rescue LexicalValidationTemporaryError
          raise if resolved.empty?
        end
      end
    end
    resolved
  end

  # Returns candidate => [source_id, ...] for positive matches.
  def usual_verb_lemmas?(language:, candidates:)
    words = Array(candidates).map(&:to_s).uniq
    confirmed = {}
    wikidata_error = nil
    wiktionary_error = nil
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

    # An unavailable source means an unconfirmed candidate is unknown, not
    # invalid. Preserve that distinction so the CLI can retry later.
    # Keep every positive confirmation even if another source was temporarily
    # unavailable. Unconfirmed candidates are not cached or saved and can be
    # retried on the next run. Raise only when no source confirmed anything.
    if confirmed.empty?
      raise wikidata_error if wikidata_error
      raise wiktionary_error if wiktionary_error
    end

    if wikidata_error || wiktionary_error
      return LexicalValidationPartialResult.new(
        confirmed,
        retryable_error: [wikidata_error, wiktionary_error].compact.map(&:message).join(' ')
      )
    end

    confirmed
  end
end
