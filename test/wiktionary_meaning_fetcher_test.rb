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

  def test_fetch_many_skips_multiword_english_glosses_in_fallback
    attempted = []
    @fetcher.stub(:fetch_verb_translation, lambda { |word, source, target|
      attempted << word if source == 'en'
      nil
    }) do
      @fetcher.stub(:fetch_verb_gloss, ->(*) { ['to be able to speak'] }) do
        result = @fetcher.fetch_many(['hablar'], word_language: 'es', meaning_language: 'nl')
        assert_empty result
      end
    end
    assert_empty attempted
  end

  def test_returns_no_glosses_when_entry_is_missing
    assert_empty @fetcher.send(:extract_verb_glosses, {}, 'de')
  end

  def test_extracts_requested_language_from_source_wiktionary_translation_templates
    wikitext = <<~WIKI
      == Русский ==
      === Значение ===
      # иметь мысли
      === Перевод ===
      {{перев|nl|[[denken]]}}
      {{перев|nl|[[размышлять|nadenken]]}}
      {{перев|de|denken}}
    WIKI

    result = @fetcher.send(:extract_wiktionary_translation_templates, wikitext, 'nl')
    assert_equal ['denken', 'nadenken'], result
  end

  def test_extracts_named_target_language_from_russian_translation_block
    wikitext = <<~WIKI
      {{перев-блок|
      |nl=[[denken]]; [[nadenken]]
      |de=[[denken]]
      }}
    WIKI

    result = @fetcher.send(:extract_wiktionary_translation_templates, wikitext, 'nl')
    assert_equal ['denken', 'nadenken'], result
  end

  def test_extracts_nested_translations_from_russian_translation_block
    wikitext = <<~WIKI
      {{перев-блок|
      nl={{t|nl|[[denken]]}}, {{t|nl|[[размышлять|nadenken]]}}
      }}
    WIKI

    result = @fetcher.send(:extract_wiktionary_translation_templates, wikitext, 'nl')
    assert_equal ['denken', 'nadenken'], result
  end

  def test_extracts_simple_translation_template_and_plain_link
    wikitext = '{{перев|nl|denken}} {{t|nl|nadenken}}'

    result = @fetcher.send(:extract_wiktionary_translation_templates, wikitext, 'nl')
    assert_equal ['denken', 'nadenken'], result
  end

  def test_extracts_french_trad_dash_translation_template
    wikitext = '{{trad-|nl|[[spreken]]}} {{trad+|nl|praten}} {{trad|de|sprechen}}'

    result = @fetcher.send(:extract_wiktionary_translation_templates, wikitext, 'nl')
    assert_equal ['spreken', 'praten'], result
  end

  def test_extracts_hebrew_named_language_translation
    wikitext = '{{תרגומי שפות|עמודות=3|הולנדית=[[spreken]], [[praten]]|אנגלית=[[speak]]}}'

    result = @fetcher.send(:extract_wiktionary_translation_templates, wikitext, 'nl')
    assert_equal ['spreken', 'praten'], result
  end

  def test_extracts_nested_french_translation_template
    wikitext = '{{trad|nl|{{lien|parler|nl}}}}'

    result = @fetcher.send(:extract_wiktionary_translation_templates, wikitext, 'nl')
    assert_equal ['parler'], result
  end

  def test_extracts_nested_template_inside_hebrew_translation_table
    wikitext = '{{תרגומי שפות|עמודות=3|הולנדית={{מונח|spreken}}, [[praten]]|אנגלית=[[speak]]}}'

    result = @fetcher.send(:extract_wiktionary_translation_templates, wikitext, 'nl')
    assert_equal ['praten'], result
  end
end
