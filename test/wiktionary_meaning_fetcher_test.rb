<sub># frozen_string_literal: true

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

  def test_returns_no_glosses_when_entry_is_missing
    assert_empty @fetcher.send(:extract_verb_glosses, {}, 'de')
  end
end
</sub>