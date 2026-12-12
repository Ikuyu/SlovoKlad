# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/wiktionary_meaning_fetcher'

class WiktionaryMeaningFetcherTest < Minitest::Test
  def setup
    @fetcher = WiktionaryMeaningFetcher.new
  end

  def test_dictionary_uri_uses_language_and_encoded_word_path
    uri = @fetcher.send(:dictionary_uri, 'להיות', 'he')

    assert_equal 'kaikki.org', uri.host
    assert_equal '/dictionary/Hebrew/meaning/%D7%9C/%D7%9C%D7%94/%D7%9C%D7%94%D7%99%D7%95%D7%AA.jsonl', uri.path
  end

  def test_extracts_only_the_requested_language_entry
    body = [
      { 'word' => 'servir', 'lang_code' => 'fr', 'pos' => 'verb',
        'senses' => [{ 'glosses' => ['to serve'] }] },
      { 'word' => 'servir', 'lang_code' => 'fr', 'pos' => 'noun',
        'senses' => [{ 'glosses' => ['service'] }] },
      { 'word' => 'servir', 'lang_code' => 'es', 'pos' => 'verb',
        'senses' => [{ 'glosses' => ['to serve'] }] }
    ].map { |entry| JSON.generate(entry) }.join("\n")

    response = Struct.new(:code, :body).new('200', body)
    @fetcher.stub(:request, ->(_uri) { response }) do
      entries = @fetcher.send(:dictionary_entries, 'servir', 'fr')
      assert_equal ['verb', 'noun'], entries.map { |entry| entry['pos'] }
    end
  end

  def test_uses_direct_translation_only_after_target_verb_validation
    source_entries = [
      { 'pos' => 'verb', 'senses' => [{ 'translations' => [
        { 'lang_code' => 'nl', 'word' => 'bediening' },
        { 'lang_code' => 'nl', 'word' => 'dienen' }
      ], 'glosses' => ['to serve'] }] }
    ]

    @fetcher.stub(:dictionary_entries, lambda { |word, language|
      if language == 'fr'
        source_entries
      elsif word == 'bediening'
        [{ 'pos' => 'noun' }]
      elsif word == 'dienen'
        [{ 'pos' => 'verb' }]
      else
        []
      end
    }) do
      @fetcher.stub(:translate, ->(*) { flunk 'Direct translation should be used' }) do
        assert_equal({ 'servir' => 'dienen' },
                     @fetcher.fetch_many(['servir'], word_language: 'fr', meaning_language: 'nl'))
      end
    end
  end

  def test_uses_english_gloss_and_checks_translated_word_as_verb
    source_entries = [
      { 'pos' => 'verb', 'senses' => [{ 'glosses' => ['to be able to, can'] }] }
    ]

    @fetcher.stub(:dictionary_entries, ->(_word, language) { language == 'es' ? source_entries : [{ 'pos' => 'verb' }] }) do
      @fetcher.stub(:direct_translations, []) do
        @fetcher.stub(:translate, ->(_gloss, _target) { 'kunnen' }) do
          assert_equal({ 'poder' => 'kunnen' },
                       @fetcher.fetch_many(['poder'], word_language: 'es', meaning_language: 'nl'))
        end
      end
    end
  end

  def test_rejects_translations_that_are_not_verbs
    source_entries = [
      { 'pos' => 'verb', 'senses' => [{ 'glosses' => ['to serve'] }] }
    ]

    @fetcher.stub(:dictionary_entries, lambda { |word, language|
      language == 'fr' ? source_entries : (word == 'bediening' ? [{ 'pos' => 'noun' }] : [])
    }) do
      @fetcher.stub(:direct_translations, []) do
        @fetcher.stub(:translate, ->(_gloss, _target) { 'bediening' }) do
          assert_empty @fetcher.fetch_many(['servir'], word_language: 'fr', meaning_language: 'nl')
        end
      end
    end
  end

  def test_rejects_unsupported_language_codes
    assert_raises(ArgumentError) do
      @fetcher.fetch_many(['word'], word_language: 'xx', meaning_language: 'nl')
    end
  end
end
