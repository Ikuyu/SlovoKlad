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
      { 'word' => 'servir', 'lang_code' => 'fr', 'pos' => 'verb', 'senses' => [] },
      { 'word' => 'servir', 'lang_code' => 'fr', 'pos' => 'noun', 'senses' => [] },
      { 'word' => 'servir', 'lang_code' => 'es', 'pos' => 'verb', 'senses' => [] }
    ].map { |entry| JSON.generate(entry) }.join("\n")

    response = Net::HTTPOK.new('1.1', '200', 'OK')
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, body)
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
      ], 'glosses' => [{ 'gloss' => 'to serve' }] }] }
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
      @fetcher.stub(:english_bridge_meaning, ->(*) { flunk 'Direct translation should be used' }) do
        assert_equal({ 'servir' => 'dienen' },
                     @fetcher.fetch_many(['servir'], word_language: 'fr', meaning_language: 'nl'))
      end
    end
  end

  def test_uses_english_wiktionary_as_bridge_to_dutch
    source_entries = [
      { 'pos' => 'verb', 'senses' => [{ 'glosses' => ['to serve'] }] }
    ]
    english_entries = [
      { 'pos' => 'verb', 'senses' => [{ 'translations' => [
        { 'lang_code' => 'nl', 'word' => 'bedienen' }
      ] }] }
    ]

    @fetcher.stub(:dictionary_entries, lambda { |word, language|
      case [word, language]
      when ['servir', 'fr'] then source_entries
      when ['serve', 'en'] then english_entries
      when ['bedienen', 'nl'] then [{ 'pos' => 'verb' }]
      else []
      end
    }) do
      assert_equal({ 'servir' => 'bedienen' },
                   @fetcher.fetch_many(['servir'], word_language: 'fr', meaning_language: 'nl'))
    end
  end

  def test_rejects_english_bridge_candidates_that_are_not_verbs
    source_entries = [
      { 'pos' => 'verb', 'senses' => [{ 'glosses' => ['to serve'] }] }
    ]
    english_entries = [
      { 'pos' => 'verb', 'senses' => [{ 'translations' => [
        { 'lang_code' => 'nl', 'word' => 'bediening' }
      ] }] }
    ]

    @fetcher.stub(:dictionary_entries, lambda { |word, language|
      case [word, language]
      when ['servir', 'fr'] then source_entries
      when ['serve', 'en'] then english_entries
      when ['bediening', 'nl'] then [{ 'pos' => 'noun' }]
      else []
      end
    }) do
      assert_empty @fetcher.fetch_many(['servir'], word_language: 'fr', meaning_language: 'nl')
    end
  end

  def test_rejects_unsupported_language_codes
    assert_raises(ArgumentError) do
      @fetcher.fetch_many(['word'], word_language: 'xx', meaning_language: 'nl')
    end
  end
end
