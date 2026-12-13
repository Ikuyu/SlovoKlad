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
    words = Array(candidates).map(&:to_s).uniq
    resolved = {}
    validation_errors = []

    begin
      exact = usual_verb_lemmas?(language: language, candidates: words)
      validation_errors << exact.retryable_error if exact.respond_to?(:retryable_error) && exact.retryable_error
      exact.each do |word, source_ids|
        resolved[word] = { lemma: word, source_ids: source_ids }
      end
    rescue LexicalValidationTemporaryError => e
      validation_errors << e.message
    end

    remaining = words.reject { |word| resolved.key?(word) }
    unless remaining.empty?
      if @wiktionary.respond_to?(:resolve_verb_lemmas)
        begin
          inflected = @wiktionary.resolve_verb_lemmas(language: language, candidates: remaining)
          lemmas = inflected.values.uniq
          unless lemmas.empty?
            lemma_confirmations = usual_verb_lemmas?(language: language, candidates: lemmas)
            validation_errors << lemma_confirmations.retryable_error if lemma_confirmations.respond_to?(:retryable_error) && lemma_confirmations.retryable_error
            inflected.each do |form, lemma|
              source_ids = lemma_confirmations[lemma]
              next unless source_ids

              resolved[form] = { lemma: lemma, source_ids: source_ids }
            end
          end
        rescue LexicalValidationTemporaryError => e
          validation_errors << e.message
        end
      end
    end

    if resolved.empty? && validation_errors.any?
      raise LexicalValidationTemporaryError, validation_errors.uniq.join(' ')
    end
    if validation_errors.any?
      LexicalValidationPartialResult.new(resolved, retryable_error: validation_errors.uniq.join(' '))
    else
      resolved
    end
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
