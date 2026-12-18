# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require_relative 'mymemory_verb_meaning_lookup'
require_relative 'dbnary_derived_verb_lookup'

# Reads multilingual entries from the English Wiktionary edition through its
# public MediaWiki API. Exact verb entries and explicitly marked verb forms are
# handled separately so inflected forms are never mistaken for lemmas.
class WiktionaryVerbLemmaValidator
  SOURCE_ID = 'wiktionary-verb-lemmas'
  DERIVATION_SOURCE_ID = 'wiktionary-derived-terms'
  ENDPOINT = 'https://en.wiktionary.org/w/api.php'
  USER_AGENT = 'SlovoKlad/1.0 (public dictionary lemma validation)'
  LANGUAGE_DATA_TEMPLATE = '{{#invoke:JSON data|export_languages||1}}'.freeze
  MIN_REQUEST_INTERVAL = 2.5
  MAX_HTTP_RETRIES = 3
  RETRY_BACKOFF_SECONDS = [15, 30, 60].freeze
  NON_VERB_POS_HEADINGS = %w[
    noun proper\ noun adjective adverb pronoun determiner article numeral
    preposition postposition conjunction interjection particle classifier
    affix prefix suffix phrase symbol letter abbreviation contraction acronym
    initialism
  ].freeze

  def initialize(language_name_lookup: nil, endpoint: ENDPOINT)
    @language_name_lookup = language_name_lookup
    @endpoint = endpoint
    @request_mutex = Mutex.new
    @last_request_at = nil
  end

  # Broad classification used by translation coverage experiments: accept exact
  # verb lemmas, grammatical verb phrases, and explicitly documented inflected
  # forms whose Wiktionary templates identify a same-language verb lemma.
  def verb_candidates?(language:, candidates:)
    usual_verb_lemmas?(language: language, candidates: candidates, include_inflected_forms: true)
  end

  def usual_verb_lemmas?(language:, candidates:, include_inflected_forms: false)
    code = language.to_s.strip.downcase
    words = Array(candidates).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    language_codes = [code]
    found = {}

    # First inspect the target language's own Wiktionary edition. These pages
    # commonly use localized language headings, so accept a POS heading only
    # when the page contains exactly one language section. Ambiguous
    # multilingual pages are left to the language-aware English edition check.
    target_endpoint = language_edition_endpoint(code)
    begin
      safe_words(words).each_slice(40) do |batch|
        document = fetch_pages(batch, endpoint: target_endpoint)
        Array(document.dig('query', 'pages')).each do |page|
          title = page['title'].to_s
          next unless batch.any? { |word| word.casecmp?(title) }

          wikitext = page_wikitext(page)
          categories = Array(page['categories']).filter_map { |category| category['title'] }
          # The local edition's category provides independent POS evidence;
          # the single-section check prevents a foreign-language homograph
          # from being accepted merely because its page is hosted there.
          verb_category = categories.any? { |category| category.match?(/verb/i) }
          verb_forms = extract_verb_form_lemmas(wikitext, language_codes)
          if verb_forms.any?
            found[title.downcase] = true if include_inflected_forms
            next
          end
          next unless verb_category && has_single_language_verb_section?(wikitext)

          found[title.downcase] = true
        end
      end
    rescue LexicalValidationTemporaryError
      # An unavailable local edition must not prevent the independent
      # language-aware English Wiktionary and Wikidata checks below.
    end

    language_name = language_name_for(code)
    if language_name.to_s.empty?
      return words.to_h { |word| [word, found.fetch(word.downcase, false)] }
    end

    remaining = words.reject { |word| found.fetch(word.downcase, false) }
    remaining.each_slice(40) do |batch|
      document = fetch_pages(batch)
      Array(document.dig('query', 'pages')).each do |page|
        title = page['title'].to_s
        next unless batch.any? { |word| word.casecmp?(title) }

        categories = Array(page['categories']).filter_map { |category| category['title'] }
        verb_category = categories.any? do |category|
          category.match?(/\ACategory:#{Regexp.escape(language_name)} verbs?(?:\z|\s)/i)
        end
        wikitext = page_wikitext(page)
        verb_section = has_verb_section?(wikitext, language_name)
        inflected_form = extract_verb_form_lemmas(wikitext, language_codes).any?
        if inflected_form
          found[title.downcase] = true if include_inflected_forms
        elsif verb_category || verb_section
          found[title.downcase] = true
        end
      end
    end

    unresolved_phrases = words.reject { |word| found.fetch(word.downcase, false) }
    found.merge!(grammatical_verb_phrases(unresolved_phrases, language_name, language_codes)) if unresolved_phrases.any?

    words.to_h { |word| [word, found.fetch(word.downcase, false)] }
  end

  # Returns true only when Wiktionary explicitly documents a same-language
  # non-verb part of speech and no verb entry or verb-form relation exists.
  # Missing pages and incomplete lexical evidence remain false/unknown.
  def definitely_non_verb_lemmas?(language:, candidates:)
    code = language.to_s.strip.downcase
    words = Array(candidates).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    language_name = language_name_for(code)
    return words.to_h { |word| [word, false] } if language_name.to_s.empty?

    result = {}
    words.each_slice(40) do |batch|
      document = fetch_pages(batch)
      Array(document.dig('query', 'pages')).each do |page|
        title = page['title'].to_s
        next unless batch.any? { |word| word.casecmp?(title) }

        wikitext = page_wikitext(page)
        same_language = has_language_section?(wikitext, language_name)
        next unless same_language
        next if has_verb_section?(wikitext, language_name)
        next if extract_verb_form_lemmas(wikitext, [code]).any?
        next unless has_non_verb_pos_section?(wikitext, language_name)

        result[title.downcase] = true
      end
    end

    words.to_h { |word| [word, result.fetch(word.downcase, false)] }
  end

  # Validate multiword verbal expressions compositionally. A verb may occur
  # anywhere in the expression: for example, reflexive pronouns can precede
  # it ("zich aankleden") and predicate adjectives can precede a copula
  # ("ziek zijn"). Exactly one uninflected verb lemma must be present; every
  # other token must have an entry in the same target language. An initial
  # infinitive marker is omitted only when its dictionary entry documents that
  # grammatical function. No language-specific token spellings are assumed.
  def grammatical_verb_phrases(candidates, language_name, language_codes)
    phrases = Array(candidates).filter_map do |candidate|
      parts = candidate.split(/\s+/)
      [candidate, parts] if parts.length >= 2
    end
    return {} if phrases.empty?

    tokens = phrases.flat_map { |_candidate, parts| parts }.uniq
    records = fetch_page_records(tokens)
    phrases.each_with_object({}) do |(candidate, parts), confirmed|
      first_text = records.find { |title, _| title.casecmp?(parts.first) }&.last
      next unless first_text

      marker = has_infinitive_marker_definition?(first_text, language_name)
      lexical_parts = marker ? parts.drop(1) : parts
      next if lexical_parts.empty?

      entries = lexical_parts.map do |token|
        records.find { |title, _| title.casecmp?(token) }&.last
      end
      next if entries.any?(&:nil?)

      verb_indexes = entries.each_index.select do |index|
        has_verb_section?(entries[index], language_name) &&
          extract_verb_form_lemmas(entries[index], language_codes).empty?
      end
      next unless verb_indexes.length == 1

      next unless entries.each_with_index.all? do |entry, index|
        index == verb_indexes.first || has_language_section?(entry, language_name)
      end

      confirmed[candidate.downcase] = true
    end
  end

  def has_language_section?(wikitext, language_name)
    wikitext.to_s.each_line.any? do |line|
      heading = line.match(/\A==([^=].*?)==\s*\z/)
      heading && heading[1].strip.casecmp?(language_name)
    end
  end

  # The gloss is explicit grammatical evidence in the language's dictionary
  # entry. This works across languages without embedding marker spellings.
  def has_infinitive_marker_definition?(wikitext, language_name)
    in_language = false
    wikitext.to_s.each_line do |line|
      if (language_heading = line.match(/\A==([^=].*?)==\s*\z/))
        in_language = language_heading[1].strip.casecmp?(language_name)
      elsif in_language && line.match?(/infinitive[- ]marker|infinitive[- ]particle|infinitival[- ]marker|infinitive.{0,80}form of a verb|(?:mark|indicate|introduce|use).{0,80}infinitive|used.{0,40}before an infinitive/i)
        return true
      end
    end
    false
  end

  # Read same-language links from Wiktionary's explicit "Derived terms"
  # section. Each linked word is later checked for verb POS by the composite
  # validator, so related nouns/adjectives are never accepted as verbs.
  def resolve_derived_verb_lemmas(language:, nouns:)
    code = language.to_s.strip.downcase
    words = Array(nouns).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    # Prefer the target language's own Wiktionary edition. Related-word
    # labels and section names are localized there, so inspect its links
    # without depending on English section headings. Candidates are then
    # checked against the normal language/POS validator on en.wiktionary.org.
    endpoint = language_edition_endpoint(code)
    fetch_page_records(words, endpoint: endpoint).each_with_object({}) do |(title, wikitext), result|
      noun = words.find { |word| word.casecmp?(title) }
      next unless noun

      links = linked_lexemes(wikitext, language_codes: [code])
      result[noun] = links if links.any?
    end
  end

  def language_edition_endpoint(code)
    "https://#{code}.wiktionary.org/w/api.php"
  end

  # The target-language edition contains localized lexical relations such as
  # related words, derived words, and etymological relatives. Collecting page
  # links is language-neutral; the separate POS/language validation prevents
  # foreign-language links and non-verbs from being accepted.
  def linked_lexemes(wikitext, language_codes: [])
    source = wikitext.to_s
    direct_links = source.scan(/\[\[([^\]|#]+)(?:\|[^\]]*)?\]\]/).flatten

    # Wiktionary commonly stores displayed lexical links in language-tagged
    # templates (for example {{l|sv|dricka}}), not literal [[...]] links.
    # Extract the term only when a positional argument identifies the target
    # language by an ISO code. This is language-neutral and lets the ordinary
    # POS validator reject unrelated links later.
    codes = Array(language_codes).map { |code| code.to_s.downcase }.uniq
    template_links = template_invocations(source).filter_map do |invocation|
      arguments = split_template_arguments(invocation)
      positional = []
      named = {}
      arguments.each do |argument|
        if (match = argument.match(/\A\s*([a-z_]+)\s*=\s*(.*?)\s*\z/i))
          named[match[1].downcase] = match[2]
        else
          positional << argument.to_s.strip
        end
      end

      language_index = positional.index { |value| codes.include?(value.downcase) }
      next unless language_index

      term = positional[language_index + 1]
      term ||= named['term'] || named['alt'] || named['word']
      term.to_s
    end

    (direct_links + template_links).filter_map do |target|
      word = target.to_s.strip
      word = word.sub(/\A\[\[([^\]|]+)(?:\|[^\]]*)?\]\]\z/, '\\1')
      next if word.empty? || word.include?(':') || word.match?(/[\[\]{}|]/)

      word
    end.uniq.first(80)
  end

  # Returns only explicit form -> lemma relationships. The composite validator
  # separately confirms each proposed lemma through Wikidata OR Wiktionary.
  def resolve_verb_lemmas(language:, candidates:)
    code = language.to_s.strip.downcase
    words = Array(candidates).map { |word| word.to_s.strip }.reject(&:empty?).uniq
    return {} unless code.match?(/\A[a-z]{2,3}\z/) && words.any?

    # Wiktionary's language-tagged form-of templates use the table's ISO code.
    # Do not make form recovery depend on Wikidata alias lookups.
    language_codes = [code]

    proposed = {}
    fetch_page_records(words).each do |title, wikitext|
      next unless words.any? { |word| word.casecmp?(title) }

      extract_verb_form_lemmas(wikitext, language_codes).each do |lemma|
        proposed[title] ||= lemma
      end
    end
    proposed
  end

  private

  # Resolve the canonical language name from Wiktionary's own ISO-code
  # registry. This keeps the dictionary validator independent of Wikidata,
  # including when Wikidata is rate-limiting requests.
  def language_name_for(code)
    if @language_name_lookup && !@language_name_lookup.is_a?(WikidataVerbLemmaValidator)
      return @language_name_lookup.language_name_for(code)
    end

    @language_names ||= {}
    return @language_names[code] if @language_names.key?(code)

    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(
      'action' => 'expandtemplates',
      'text' => LANGUAGE_DATA_TEMPLATE,
      'prop' => 'wikitext',
      'format' => 'json'
    )
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/json'
    request['User-Agent'] = USER_AGENT
    response = request_with_rate_limit_retries(uri, request)
    unless response.is_a?(Net::HTTPSuccess)
      if %w[429 500 502 503 504].include?(response.code)
        raise LexicalValidationTemporaryError, "Wiktionary language metadata is temporarily unavailable (HTTP #{response.code})."
      end
      raise "Wiktionary language metadata HTTP #{response.code}"
    end

    expanded = JSON.parse(response.body).dig('expandtemplates', 'wikitext').to_s
    names = JSON.parse(expanded)
    @language_names.merge!(names.transform_keys { |key| key.to_s.downcase })
    @language_names[code]
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise LexicalValidationTemporaryError, "Wiktionary language metadata is temporarily unreachable (#{e.class}: #{e.message})."
  rescue JSON::ParserError
    raise LexicalValidationTemporaryError, 'Wiktionary returned unreadable language metadata.'
  end

  # ISO alias metadata improves cross-code template matching, but it is
  # supplementary: a temporary outage must not block exact Wiktionary checks
  # or matching against the table's own standardized language code.
  def safe_words(words)
    words.reject { |word| word.include?('|') || word.match?(/[\r\n]/) }
  end

  def page_wikitext(page)
    page.dig('revisions', 0, 'slots', 'main', 'content') ||
      page.dig('revisions', 0, 'slots', 'main', '*') ||
      page.dig('revisions', 0, 'content') || ''
  end

  # Wiktionary documents verb form of as equivalent to inflection of with
  # p=v. For inflection of itself, require an explicit verb POS parameter.
  def extract_verb_form_lemmas(wikitext, language_code)
    template_invocations(wikitext).filter_map do |invocation|
      parts = split_template_arguments(invocation)
      template_name = parts.shift.to_s.strip.downcase
      positional = []
      named = {}
      parts.each do |argument|
        if (match = argument.match(/\A\s*([a-z_]+)\s*=\s*(.*?)\s*\z/i))
          named[match[1].downcase] = match[2]
        else
          positional << argument.strip
        end
      end

      # Wiktionary has both shared form-of templates and language-specific
      # templates. Some language-specific templates encode the language in
      # the name and take the lemma as their first positional argument.
      prefixed_language = template_name.match(/\A([a-z]{2,3})-(?:verb form of|verb-form-[a-z-]+|(?:present|past|simple past|future|present participle|past participle|third-person singular) of)\z/)
      generic_verb_form = [
        'verb form of', 'past of', 'simple past of', 'present of', 'future of',
        'present participle of', 'past participle of', 'participle of',
        'third-person singular of', 'first-person singular of', 'second-person singular of'
      ].include?(template_name)
      prefixed_verb_form = !prefixed_language.nil?
      inflection_template = template_name == 'inflection of'
      next unless generic_verb_form || prefixed_verb_form || inflection_template

      if prefixed_verb_form
        template_language = prefixed_language[1]
      else
        template_language = named['1'] || named['lang'] || positional.shift
      end
      lemma = named['2'] || named['lemma'] || positional.shift
      next unless Array(language_code).map { |value| value.to_s.downcase }.include?(template_language.to_s.downcase)
      next if lemma.to_s.empty?

      if inflection_template
        pos = named['p'] || named['pos']
        next unless %w[v vb verb].include?(pos.to_s.downcase)
      end

      lemma = lemma.to_s.strip
      lemma = lemma.sub(/\A\[\[/, '').sub(/\|.*\z/, '').sub(/\]\]\z/, '').strip
      lemma unless lemma.empty? || lemma.include?(',')
    end.uniq
  end

  # Extracts balanced template bodies, including outer templates whose
  # arguments contain other templates. The previous flat regex silently
  # skipped those entries because it stopped at the first nested braces.
  def template_invocations(wikitext)
    source = wikitext.to_s
    stack = []
    invocations = []
    index = 0

    while index < source.length - 1
      pair = source[index, 2]
      if pair == '{{'
        stack << index
        index += 2
      elsif pair == '}}' && stack.any?
        opening = stack.pop
        invocations << source[(opening + 2)...index]
        index += 2
      else
        index += 1
      end
    end

    invocations
  end

  # Split only on pipes belonging to the current template; pipes in nested
  # templates or wikilinks are part of an argument, not argument separators.
  def split_template_arguments(invocation)
    parts = []
    start = 0
    template_depth = 0
    link_depth = 0
    index = 0

    while index < invocation.length
      pair = invocation[index, 2]
      if pair == '{{'
        template_depth += 1
        index += 2
      elsif pair == '}}' && template_depth.positive?
        template_depth -= 1
        index += 2
      elsif pair == '[['
        link_depth += 1
        index += 2
      elsif pair == ']]' && link_depth.positive?
        link_depth -= 1
        index += 2
      elsif invocation[index] == '|' && template_depth.zero? && link_depth.zero?
        parts << invocation[start...index]
        start = index + 1
        index += 1
      else
        index += 1
      end
    end

    parts << invocation[start..]
    parts
  end

  def fetch_page_records(words, endpoint: @endpoint)
    records = {}
    safe_words(words).each_slice(40) do |batch|
      document = fetch_pages(batch, endpoint: endpoint)
      Array(document.dig('query', 'pages')).each do |page|
        records[page['title'].to_s] = page_wikitext(page)
      end
    end
    records
  end

  # Wiktionary language/POS headings are useful independent evidence when
  # category metadata is missing or inconsistent.
  # On a language-specific Wiktionary edition, language headings are
  # localized. A verb POS section is accepted only when the page has one
  # language section, preventing accidental acceptance of a foreign-language
  # homograph on a multilingual page.
  def has_single_language_verb_section?(wikitext)
    lines = wikitext.to_s.each_line.to_a
    language_sections = lines.each_index.select do |index|
      lines[index].match?(/\A==[^=].*?==\s*\z/)
    end
    return false unless language_sections.length == 1

    start_index = language_sections.first
    lines[(start_index + 1)..].to_a.any? do |line|
      next false unless (heading = line.match(/\A={3,}\s*(.*?)\s*=+\s*\z/))

      %w[verb verb\ phrase].include?(heading[1].strip.downcase)
    end
  end

  def has_verb_section?(wikitext, language_name)
    in_language = false
    wikitext.to_s.each_line do |line|
      if (language_heading = line.match(/\A==([^=].*?)==\s*\z/))
        in_language = language_heading[1].strip.casecmp?(language_name)
      elsif in_language && (part_of_speech_heading = line.match(/\A={3,}\s*(.*?)\s*=+\s*\z/))
        heading = part_of_speech_heading[1].strip.downcase
        return true if %w[verb verb\ phrase].include?(heading)
      end
    end
    false
  end

  def has_non_verb_pos_section?(wikitext, language_name)
    in_language = false
    wikitext.to_s.each_line do |line|
      if (language_heading = line.match(/\A==([^=].*?)==\s*\z/))
        in_language = language_heading[1].strip.casecmp?(language_name)
      elsif in_language && (part_of_speech_heading = line.match(/\A={3,}\s*(.*?)\s*=+\s*\z/))
        heading = part_of_speech_heading[1].strip.downcase
        return true if NON_VERB_POS_HEADINGS.include?(heading)
      end
    end
    false
  end

  def request_with_rate_limit_retries(uri, request)
    retries = 0
    loop do
      wait_for_wiktionary_request_slot
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                                 open_timeout: 8, read_timeout: 20) { |http| http.request(request) }
      return response unless %w[429 500 502 503 504].include?(response.code) && retries < MAX_HTTP_RETRIES

      delay = wiktionary_retry_delay(response, retries)
      retries += 1
      sleep(delay)
    end
  end

  def wiktionary_retry_delay(response, retry_index)
    retry_after = response['Retry-After'].to_s.strip
    unless retry_after.empty?
      seconds = Float(retry_after)
      return [[seconds, 1].max, 120].min
    end

    RETRY_BACKOFF_SECONDS.fetch(retry_index, RETRY_BACKOFF_SECONDS.last)
  rescue ArgumentError
    RETRY_BACKOFF_SECONDS.fetch(retry_index, RETRY_BACKOFF_SECONDS.last)
  end

  def wait_for_wiktionary_request_slot
    @request_mutex.synchronize do
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      if @last_request_at
        remaining = MIN_REQUEST_INTERVAL - (now - @last_request_at)
        sleep(remaining) if remaining.positive?
      end
      @last_request_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end

  def fetch_pages(words, endpoint: @endpoint)
    uri = URI(endpoint)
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
    response = request_with_rate_limit_retries(uri, request)
    unless response.is_a?(Net::HTTPSuccess)
      # Not every ISO language has its own Wiktionary subdomain. In that
      # case, keep Wikidata and the main English-edition validator usable.
      return { 'query' => { 'pages' => [] } } if response.code == '404' && endpoint != @endpoint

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

# Wikidata Lexemes and Wiktionary share a language-neutral validation interface.
# A candidate is accepted when either independent source confirms its language
# and verb part of speech; inflected forms are resolved separately.
class CompositeVerbLemmaValidator
  # Wikidata is opt-in only: its public endpoint is rate-limited and must not
  # be a runtime dependency. The default path uses Wiktionary and other
  # independent lexical sources.
  def initialize(wikidata: nil, wiktionary: nil, dbnary: DBnaryDerivedVerbLookup.new)
    @wikidata = wikidata
    @wiktionary = wiktionary || WiktionaryVerbLemmaValidator.new
    @dbnary = dbnary
  end

  def usual_verb_lemma?(language:, candidate:)
    usual_verb_lemmas?(language: language, candidates: [candidate])[candidate]
  end

  def resolve_verb_lemmas(language:, candidates:)
    words = Array(candidates).map(&:to_s).uniq
    resolved = {}
    validation_errors = []

    # First resolve explicit inflection-to-lemma relations from DBnary.
    if words.any? && @dbnary.respond_to?(:resolve_verb_lemmas)
      begin
        inflected = @dbnary.resolve_verb_lemmas(language: language, candidates: words)
        lemmas = inflected.values.uniq
        if lemmas.any?
          confirmations = usual_verb_lemmas?(language: language, candidates: lemmas)
          validation_errors << confirmations.retryable_error if confirmations.respond_to?(:retryable_error) && confirmations.retryable_error
          inflected.each do |form, lemma|
            source_ids = confirmations[lemma]
            resolved[form] = {
              lemma: lemma,
              source_ids: ([DBnaryDerivedVerbLookup::VERB_SOURCE_ID] + Array(source_ids)).uniq
            } if source_ids
          end
        end
      rescue LexicalValidationTemporaryError => e
        validation_errors << e.message
      end
    end

    remaining = words.reject { |word| resolved.key?(word) }
    if remaining.any?
      begin
        exact = usual_verb_lemmas?(language: language, candidates: remaining)
        validation_errors << exact.retryable_error if exact.respond_to?(:retryable_error) && exact.retryable_error
        exact.each { |word, source_ids| resolved[word] = { lemma: word, source_ids: source_ids } }
      rescue LexicalValidationTemporaryError => e
        validation_errors << e.message
      end
    end

    remaining = words.reject { |word| resolved.key?(word) }
    if remaining.any? && @wiktionary.respond_to?(:resolve_verb_lemmas)
      begin
        inflected = @wiktionary.resolve_verb_lemmas(language: language, candidates: remaining)
        lemmas = inflected.values.uniq
        if lemmas.any?
          confirmations = usual_verb_lemmas?(language: language, candidates: lemmas)
          validation_errors << confirmations.retryable_error if confirmations.respond_to?(:retryable_error) && confirmations.retryable_error
          inflected.each do |form, lemma|
            source_ids = confirmations[lemma]
            resolved[form] = { lemma: lemma, source_ids: source_ids } if source_ids
          end
        end
      rescue LexicalValidationTemporaryError => e
        validation_errors << e.message
      end
    end

    # A translated noun may have an explicitly documented verb derivation.
    remaining_nouns = words.reject { |word| resolved.key?(word) }
    derivation_evidence = Hash.new { |hash, noun| hash[noun] = Hash.new { |inner, lemma| inner[lemma] = [] } }
    if remaining_nouns.any?
      [
        [@dbnary, DBnaryDerivedVerbLookup::SOURCE_ID],
        [@wiktionary, WiktionaryVerbLemmaValidator::DERIVATION_SOURCE_ID],
        [@wikidata, 'wikidata-derived-lexeme']
      ].select { |source, _source_id| !source.nil? }.each do |source, source_id|
        next unless source.respond_to?(:derived_verb_lemmas) || source.respond_to?(:resolve_derived_verb_lemmas)

        begin
          lookup = source.respond_to?(:derived_verb_lemmas) ? :derived_verb_lemmas : :resolve_derived_verb_lemmas
          derivations = source.public_send(lookup, language: language, nouns: remaining_nouns)
          derivations.each do |noun, candidates|
            Array(candidates).each { |candidate| derivation_evidence[noun][candidate] << source_id }
          end
        rescue LexicalValidationTemporaryError => e
          validation_errors << e.message
        end
      end
    end

    proposals = derivation_evidence.values.flat_map(&:keys).uniq
    if proposals.any?
      begin
        confirmations = usual_verb_lemmas?(language: language, candidates: proposals)
        validation_errors << confirmations.retryable_error if confirmations.respond_to?(:retryable_error) && confirmations.retryable_error
        derivation_evidence.each do |noun, candidates|
          valid = candidates.keys.select { |candidate| confirmations[candidate] }
          next unless valid.length == 1

          lemma = valid.first
          resolved[noun] = {
            lemma: lemma,
            source_ids: (candidates[lemma] + confirmations[lemma]).uniq
          }
        end
      rescue LexicalValidationTemporaryError => e
        validation_errors << e.message
      end
    end

    if resolved.empty? && validation_errors.any?
      raise LexicalValidationTemporaryError, validation_errors.uniq.join(' ')
    end
    return LexicalValidationPartialResult.new(resolved, retryable_error: validation_errors.uniq.join(' ')) if validation_errors.any?

    resolved
  end

  # Returns candidate => [source_id, ...] for positive matches.
  def usual_verb_lemmas?(language:, candidates:)
    words = Array(candidates).map(&:to_s).uniq
    confirmed = {}
    dbnary_error = nil
    wikidata_error = nil
    wiktionary_error = nil

    begin
      results = @dbnary.usual_verb_lemmas?(language: language, candidates: words)
      words.each { |word| confirmed[word] = [DBnaryDerivedVerbLookup::VERB_SOURCE_ID] if results[word] }
    rescue LexicalValidationTemporaryError => e
      dbnary_error = e
    end

    remaining = words.reject { |word| confirmed.key?(word) }
    if remaining.any?
      begin
        results = @wiktionary.usual_verb_lemmas?(language: language, candidates: remaining)
        remaining.each { |word| confirmed[word] = [WiktionaryVerbLemmaValidator::SOURCE_ID] if results[word] }
      rescue LexicalValidationTemporaryError => e
        wiktionary_error = e
      end
    end

    remaining = words.reject { |word| confirmed.key?(word) }
    if remaining.any? && @wikidata
      begin
        results = @wikidata.usual_verb_lemmas?(language: language, candidates: remaining)
        remaining.each { |word| confirmed[word] = [WikidataVerbLemmaValidator::SOURCE_ID] if results[word] }
      rescue LexicalValidationTemporaryError => e
        wikidata_error = e
      end
    end

    if confirmed.empty?
      raise dbnary_error if dbnary_error
      raise wikidata_error if wikidata_error
      raise wiktionary_error if wiktionary_error
    end
    if dbnary_error || wikidata_error || wiktionary_error
      return LexicalValidationPartialResult.new(
        confirmed,
        retryable_error: [dbnary_error, wikidata_error, wiktionary_error].compact.map(&:message).join(' ')
      )
    end
    confirmed
  end
end
