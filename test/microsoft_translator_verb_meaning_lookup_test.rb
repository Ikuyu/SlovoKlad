# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require_relative '../models/microsoft_translator_verb_meaning_lookup'

class MicrosoftTranslatorVerbMeaningLookupTest < Minitest::Test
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
    @directory = Dir.mktmpdir('ms-translator-lookup')
    @validator = AcceptLemma.new
    @lookup = MicrosoftTranslatorVerbMeaningLookup.new(
      api_key: 'test-key',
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
    assert_equal %w[microsoft-translator-v3 wikidata-verb-lemmas], result[:source_ids]
  end

  def test_rejects_a_translation_not_confirmed_as_a_target_verb_lemma
    validator = AcceptLemma.new(accepted: false)
    lookup = MicrosoftTranslatorVerbMeaningLookup.new(
      api_key: 'test-key',
      validator: validator,
      cache_path: File.join(@directory, 'other-cache.json')
    )
    lookup.define_singleton_method(:translate) { |_source, _text, _target| 'he goes' }

    assert_nil lookup.lookup(language: 'he', lemma: 'כתב', target_language: 'nl')
    assert_match(/not confirmed/, lookup.last_error)
  end

  def test_requires_an_api_key
    assert_raises(MicrosoftTranslatorVerbMeaningLookup::ConfigurationError) do
      MicrosoftTranslatorVerbMeaningLookup.new(api_key: nil, cache_path: File.join(@directory, 'x.json'))
    end
  end

  def test_exposes_translation_and_lexical_validation_sources
    ids = %w[microsoft-translator-v3 wikidata-verb-lemmas]

    assert_equal ids, @lookup.sources_for(ids).map { |source| source['id'] }
  end
end
