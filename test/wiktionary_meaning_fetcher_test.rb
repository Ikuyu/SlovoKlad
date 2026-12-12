<sub># frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/wiktionary_meaning_fetcher'

class WiktionaryMeaningFetcherTest < Minitest::Test
  def setup
    @fetcher = WiktionaryMeaningFetcher.new
  end

  def test_extracts_only_the_requested_language_from_the_source_entry
    wikitext = <<~WIKITEXT
      ==English==
      ===Noun===
      ====Translations====
      * Dutch: {{t|nl|verkeerde betekenis}}
      ===Verb===
      English definition.
      ====Translations====
      * Dutch: {{t|nl|werken}}, {{t+|nl|arbeiden}}
      * German: {{t|de|arbeiten}}
      ===References===
      A reference.
      ==French==
      ===Translations===
      * Dutch: {{t|nl|travailler}}
    WIKITEXT

    assert_equal 'werken; arbeiden', @fetcher.send(:extract_translation, wikitext, 'English', 'nl')
  end

  def test_returns_nil_when_source_entry_or_translation_is_missing
    wikitext = "==English==\n===Verb===\nA definition.\n"
    assert_nil @fetcher.send(:extract_translation, wikitext, 'English', 'nl')
    assert_nil @fetcher.send(:extract_translation, wikitext, 'German', 'nl')
  end

  def test_resolves_custom_source_language_names_from_wiktionary
    @fetcher.define_singleton_method(:api_request) do |parameters|
      if parameters[:text].include?('getCanonicalName')
        { 'expandtemplates' => { 'wikitext' => 'Polish' } }
      else
        { 'expandtemplates' => { 'wikitext' => '1' } }
      end
    end

    assert_equal 'Polish', @fetcher.send(:wiktionary_language_name, 'pl')
  end

  def test_returns_no_source_language_name_for_unknown_custom_code
    @fetcher.define_singleton_method(:api_request) do |parameters|
      if parameters[:text].include?('getCanonicalName')
        { 'expandtemplates' => { 'wikitext' => '' } }
      else
        { 'expandtemplates' => { 'wikitext' => '1' } }
      end
    end

    assert_nil @fetcher.send(:wiktionary_language_name, 'custom-code')
  end

  def test_skips_custom_source_language_codes_not_known_to_wiktionary
    @fetcher.define_singleton_method(:api_request) do |parameters|
      if parameters[:text].include?('getCanonicalName')
        { 'expandtemplates' => { 'wikitext' => '' } }
      else
        { 'expandtemplates' => { 'wikitext' => '1' } }
      end
    end

    assert_equal({}, @fetcher.fetch_meanings([], source_language: 'custom-code', target_language: 'nl'))
  end

  def test_validates_language_codes_against_wiktionary
    @fetcher.define_singleton_method(:api_request) do |_parameters|
      { 'expandtemplates' => { 'wikitext' => '1' } }
    end

    assert_equal 'nl', @fetcher.validate_language!('NL')
  end

  def test_accepts_any_language_code_known_to_wiktionary
    requested_codes = []

    @fetcher.define_singleton_method(:api_request) do |parameters|
      requested_codes << parameters[:text].match(/\|([a-z0-9-]+)\}\}/)[1]
      { 'expandtemplates' => { 'wikitext' => '1' } }
    end

    %w[pl zh ar eo].each do |code|
      assert_equal code, @fetcher.validate_language!(code)
    end

    assert_equal %w[pl zh ar eo], requested_codes
  end

  def test_rejects_language_codes_not_available_on_wiktionary
    @fetcher.define_singleton_method(:api_request) do |_parameters|
      { 'expandtemplates' => { 'wikitext' => '' } }
    end

    assert_raises(ArgumentError) { @fetcher.validate_language!('xx') }
  end
  def test_extracts_all_verb_sections_and_additional_translation_template_variants
    wikitext = <<~WIKITEXT
      ==English==
      ===Verb===
      ====Translations====
      * Dutch: {{tt+|nl|werken}}
      ===Verb 2===
      ====Translations====
      * Dutch: {{t+check|nl|arbeiden}}
    WIKITEXT

    assert_equal 'werken; arbeiden', @fetcher.send(:extract_translation, wikitext, 'English', 'nl')
  end

  def test_maps_redirected_lemma_to_the_returned_page
    @fetcher.define_singleton_method(:api_request) do |parameters|
      case parameters[:action]
      when 'expandtemplates'
        if parameters[:text].include?('getCanonicalName')
          { 'expandtemplates' => { 'wikitext' => 'English' } }
        else
          { 'expandtemplates' => { 'wikitext' => '1' } }
        end
      else
        {
          'query' => {
            'redirects' => [{ 'from' => 'am', 'to' => 'be' }],
            'pages' => [{
              'title' => 'be',
              'revisions' => [{
                'slots' => {
                  'main' => {
                    'content' => "==English==\n===Verb===\n====Translations====\n* Dutch: {{t|nl|zijn}}"
                  }
                }
              }]
            }]
          }
        }
      end
    end

    verb = Struct.new(:infinitive).new('am')
    assert_equal({ 'am' => 'zijn' }, @fetcher.fetch_meanings([verb], source_language: 'en', target_language: 'nl'))
  end

end
</sub>