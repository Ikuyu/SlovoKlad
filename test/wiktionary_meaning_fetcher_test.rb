# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/wiktionary_meaning_fetcher'

class WiktionaryMeaningFetcherTest < Minitest::Test
  def setup
    @fetcher = WiktionaryMeaningFetcher.new
  end

  def test_extracts_only_verb_senses_for_requested_word_language
    document = {
      'definitions' => [
        {
          'lang_code' => 'de',
          'pos' => 'verb',
          'senses' => [
            { 'glosses' => ['gaan', 'zich verplaatsen'] },
            { 'glosses' => ['bewegen'] }
          ]
        },
        {
          'lang_code' => 'de',
          'pos' => 'noun',
          'senses' => [{ 'glosses' => ['gang'] }]
        },
        {
          'lang_code' => 'fr',
          'pos' => 'verb',
          'senses' => [{ 'glosses' => ['aller'] }]
        }
      ]
    }

    result = @fetcher.send(:extract_verb_glosses, document, 'de')
    assert_equal ['gaan', 'zich verplaatsen', 'bewegen'], result
  end

  def test_extracts_target_language_translations_only_for_verb_entries
    document = {
      'translations' => [
        {
          'lang_code' => 'fr',
          'pos' => 'verb',
          'translations' => [
            { 'lang_code' => 'nl', 'word' => 'gaan' },
            { 'lang_code' => 'de', 'word' => 'gehen' }
          ]
        },
        {
          'lang_code' => 'fr',
          'pos' => 'noun',
          'translations' => [{ 'lang_code' => 'nl', 'word' => 'gang' }]
        },
        {
          'lang_code' => 'es',
          'pos' => 'verb',
          'translations' => [{ 'lang_code' => 'nl', 'word' => 'ir' }]
        }
      ]
    }

    result = @fetcher.send(:extract_verb_translations, document, 'fr', 'nl')
    assert_equal ['gaan'], result
  end

  def test_accepts_legacy_translation_code_field
    document = {
      'translations' => [
        {
          'lang_code' => 'it',
          'pos' => 'verb',
          'translations' => [{ 'code' => 'nl', 'word' => 'zijn' }]
        }
      ]
    }

    result = @fetcher.send(:extract_verb_translations, document, 'it', 'nl')
    assert_equal ['zijn'], result
  end

  def test_rate_limited_request_returns_immediately_without_retrying
    response = Struct.new(:code).new('429')
    http = Object.new
    calls = 0
    http.define_singleton_method(:request) do |_request|
      calls += 1
      response
    end

    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      result = @fetcher.send(:request, URI('https://example.test/'))
      assert_same response, result
    end

    assert_equal 1, calls
  end

  def test_fetch_many_uses_direct_verb_translation_without_fallback
    calls = []
    @fetcher.stub(:fetch_verb_translation, lambda { |word, source, target|
      calls << [word, source, target]
      { 'hablar' => 'spreken', 'parler' => 'praten' }[word]
    }) do
      @fetcher.stub(:fetch_verb_gloss, ->(*) { flunk 'English fallback should not be used' }) do
        result = @fetcher.fetch_many(%w[hablar parler], word_language: 'es', meaning_language: 'nl')
        assert_equal({ 'hablar' => 'spreken', 'parler' => 'praten' }, result)
      end
    end
    assert_equal [['hablar', 'es', 'nl'], ['parler', 'es', 'nl']], calls
  end

  def test_fetch_many_uses_single_word_english_gloss_as_fallback
    @fetcher.stub(:fetch_verb_translation, lambda { |_word, source, target|
      source == 'en' && target == 'nl' ? 'spreken' : nil
    }) do
      @fetcher.stub(:fetch_verb_gloss, ->(_word, _source, _gloss_language) { ['to speak', 'speech'] }) do
        result = @fetcher.fetch_many(['hablar'], word_language: 'es', meaning_language: 'nl')
        assert_equal({ 'hablar' => 'spreken' }, result)
      end
    end
  end

  def test_fetch_many_skips_multiword_glosses_and_tries_later_single_word_glosses
    attempted = []
    @fetcher.stub(:fetch_verb_translation, lambda { |word, source, target|
      attempted << word if source == 'en'
      word == 'can' ? 'kunnen' : nil
    }) do
      @fetcher.stub(:fetch_verb_gloss, ->(*) { ['to be able to speak', 'to can', 'to be capable', 'to can'] }) do
        result = @fetcher.fetch_many(['hablar'], word_language: 'es', meaning_language: 'nl')
        assert_equal({ 'hablar' => 'kunnen' }, result)
      end
    end
    assert_equal ['can'], attempted
  end

  def test_returns_no_glosses_when_entry_is_missing
    assert_empty @fetcher.send(:extract_verb_glosses, {}, 'de')
  end

end
