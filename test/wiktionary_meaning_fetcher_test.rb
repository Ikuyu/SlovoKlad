# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/wiktionary_meaning_fetcher'

class WiktionaryMeaningFetcherTest < Minitest::Test
  def setup
    @fetcher = WiktionaryMeaningFetcher.new
  end

  def test_extracts_only_verb_senses_for_requested_word_language
    document = {
      'entries' => [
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
    assert_equal ['gaan', 'bewegen'], result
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

  def test_returns_no_glosses_when_entry_is_missing
    assert_empty @fetcher.send(:extract_verb_glosses, {}, 'de')
  end
end
