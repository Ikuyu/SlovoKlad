# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require_relative '../models/google_translate_verb_meaning_lookup'

class GoogleTranslateVerbMeaningLookupTest < Minitest::Test
  class AcceptLemma
    attr_reader :checked

    def initialize(accepted: true)
      @accepted = accepted
      @checked = []
    end

    def usual_verb_lemma?(language:, candidate:)
      @checked << [language, candidate]
      @accepted
    end
  end

  def setup
    @directory = Dir.mktmpdir('google-translate-lookup')
    @validator = AcceptLemma.new
    @lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: @validator,
      cache_path: File.join(@directory, 'cache.json')
    )
    @lookup.define_singleton_method(:translate) do |_source_language, source_text, _target_language|
      "translation of #{source_text}"
    end
  end

  def teardown
    FileUtils.remove_entry(@directory)
  end

  def test_uses_exact_source_form_and_checks_target_lemma
    result = @lookup.lookup(language: 'he', lemma: 'הוא כתב', target_language: 'nl')

    assert_equal 'translation of הוא כתב', result[:meaning]
    assert_equal [['nl', 'translation of הוא כתב']], @validator.checked
    assert_equal %w[google-translate-web-endpoint wikidata-verb-lemmas], result[:source_ids]
  end

  def test_rejects_candidate_not_confirmed_as_target_verb_lemma
    validator = AcceptLemma.new(accepted: false)
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'rejected.json')
    )
    lookup.define_singleton_method(:translate) { |_source, _text, _target| 'he goes' }

    assert_nil lookup.lookup(language: 'en', lemma: 'goes', target_language: 'nl')
    assert_match(/not confirmed/, lookup.last_error)
  end

  def test_stops_requests_after_provider_is_marked_blocked
    calls = 0
    @lookup.define_singleton_method(:translate) do |_source, _text, _target|
      calls += 1
      @provider_blocked = true
      @last_error = 'HTTP 429'
      nil
    end

    assert_nil @lookup.lookup(language: 'en', lemma: 'go', target_language: 'nl')
    assert @lookup.provider_blocked?
    assert_nil @lookup.lookup(language: 'en', lemma: 'come', target_language: 'nl')
    assert_equal 1, calls
    assert_match(/no further provider requests/, @lookup.last_error)
  end

  def test_exposes_translation_and_lexical_validation_sources
    ids = %w[google-translate-web-endpoint wikidata-verb-lemmas]
    assert_equal ids, @lookup.sources_for(ids).map { |source| source['id'] }
  end

  def test_google_hebrew_language_code_is_iw
    assert_equal 'iw', GoogleTranslateVerbMeaningLookup::GOOGLE_LANGUAGE_CODES.fetch('he')
  end
end
