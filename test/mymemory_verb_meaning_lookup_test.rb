# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require_relative '../models/mymemory_verb_meaning_lookup'

class MyMemoryVerbMeaningLookupTest < Minitest::Test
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
    @directory = Dir.mktmpdir('mymemory-lookup')
    @validator = AcceptLemma.new
    @lookup = MyMemoryVerbMeaningLookup.new(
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

  def test_uses_the_source_form_as_given_and_checks_the_target_lemma
    result = @lookup.lookup(language: 'he', lemma: 'הוא כתב', target_language: 'nl')

    assert_equal 'translation of הוא כתב', result[:meaning]
    assert_equal [['nl', 'translation of הוא כתב']], @validator.checked
    assert_equal %w[mymemory-translation-api wikidata-verb-lemmas], result[:source_ids]
  end

  def test_rejects_a_translation_not_confirmed_as_a_target_verb_lemma
    validator = AcceptLemma.new(accepted: false)
    lookup = MyMemoryVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'other-cache.json')
    )
    lookup.define_singleton_method(:translate) { |_source, _text, _target| 'he goes' }

    assert_nil lookup.lookup(language: 'he', lemma: 'כתב', target_language: 'nl')
    assert_match(/not confirmed/, lookup.last_error)
  end

  def test_translate_only_returns_raw_candidate_for_shared_validation
    result = @lookup.translate_only(language: 'en', lemma: 'go', target_language: 'nl')

    assert_equal 'translation of go', result[:candidate]
    assert_equal 'mymemory-translation-api', result[:source_id]
  end

  def test_reports_anonymous_daily_quota_exhaustion_as_retryable
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'responseStatus' => 403,
        'responseDetails' => 'MYMEMORY WARNING: YOU USED ALL AVAILABLE FREE REQUESTS FOR TODAY'
      )
    end
    calls = 0
    fake_http = Object.new
    fake_http.define_singleton_method(:request) do |_request|
      calls += 1
      response
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      lookup = MyMemoryVerbMeaningLookup.new(
        validator: @validator,
        cache_path: File.join(@directory, 'quota-cache.json')
      )
      result = lookup.translate_only(language: 'en', lemma: 'go', target_language: 'nl')

      assert_equal true, result[:retryable]
      assert_match(/anonymous translation quota/, result[:error])
      second = lookup.translate_only(language: 'en', lemma: 'come', target_language: 'nl')
      assert_equal true, second[:retryable]
      assert_equal 1, calls
    end
  end

  def test_does_not_require_an_api_key_or_account
    lookup = MyMemoryVerbMeaningLookup.new(
      validator: @validator,
      cache_path: File.join(@directory, 'no-key-cache.json')
    )

    refute_nil lookup
  end

  def test_exposes_translation_and_lexical_validation_sources
    ids = %w[mymemory-translation-api wikidata-verb-lemmas]

    assert_equal ids, @lookup.sources_for(ids).map { |source| source['id'] }
  end

  def test_rejects_source_text_over_api_byte_limit_before_request
    lookup = MyMemoryVerbMeaningLookup.new(
      validator: @validator,
      cache_path: File.join(@directory, 'large-cache.json')
    )
    called = false
    lookup.define_singleton_method(:translate) do |_source, _text, _target|
      called = true
      'should not be called'
    end

    assert_nil lookup.lookup(language: 'en', lemma: 'x' * 501, target_language: 'nl')
    refute called
    assert_match(/500-byte/, lookup.last_error)
  end
end
