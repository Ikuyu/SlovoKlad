# frozen_string_literal: true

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


  def test_uses_wiktapi_verb_translation_for_the_requested_target_language
    response = Net::HTTPOK.new('1.1', '200', 'OK')
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, {
      entries: [
        { pos: 'noun', lang_code: 'fr', translations: [{ lang_code: 'nl', word: 'wrong' }] },
        { pos: 'verb', lang_code: 'fr', translations: [
          { lang_code: 'nl', word: 'zijn' },
          { lang_code: 'de', word: 'sein' }
        ], senses: [] }
      ]
    }.to_json)

    http = Object.new
    http.define_singleton_method(:request) { |_request| response }
    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      assert_equal 'zijn', @fetcher.send(:fetch_wiktapi_translation, 'être', 'fr', 'nl')
    end
  end

  def test_returns_nil_when_wiktapi_has_no_translation_for_the_requested_language
    response = Net::HTTPOK.new('1.1', '200', 'OK')
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, {
      entries: [{ pos: 'verb', lang_code: 'fr', translations: [{ lang_code: 'de', word: 'sein' }], senses: [] }]
    }.to_json)

    http = Object.new
    http.define_singleton_method(:request) { |_request| response }
    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      assert_nil @fetcher.send(:fetch_wiktapi_translation, 'être', 'fr', 'nl')
    end
  end


  def test_stops_using_mymemory_after_the_daily_quota_is_reached
    response = Net::HTTPOK.new('1.1', '200', 'OK')
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, {
      responseStatus: 429,
      responseDetails: 'Daily translation quota exceeded'
    }.to_json)

    request_count = 0
    http = Object.new
    http.define_singleton_method(:request) do |_request|
      request_count += 1
      response
    end

    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      assert_nil @fetcher.send(:translate_english_gloss, 'to be', 'nl')
      assert @fetcher.mymemory_quota_exceeded
      assert_nil @fetcher.send(:translate_english_gloss, 'to have', 'nl')
    end

    assert_equal 1, request_count
  end

  def test_translates_english_verb_gloss_into_requested_target_language
    definitions = Net::HTTPOK.new('1.1', '200', 'OK')
    definitions.instance_variable_set(:@read, true)
    definitions.instance_variable_set(:@body, {
      entries: [
        { pos: 'noun', lang_code: 'fr', senses: [{ glosses: ['wrong'] }], translations: [] },
        { pos: 'verb', lang_code: 'fr', senses: [{ glosses: ['to be'] }], translations: [] }
      ]
    }.to_json)
    translation = Net::HTTPOK.new('1.1', '200', 'OK')
    translation.instance_variable_set(:@read, true)
    translation.instance_variable_set(:@body, {
      responseStatus: 200,
      responseData: { translatedText: 'zijn' }
    }.to_json)

    responses = [definitions, translation]
    http = Object.new
    http.define_singleton_method(:request) { |_request| responses.shift }
    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      assert_equal 'zijn', @fetcher.send(:fetch_english_gloss_translation, 'être', 'fr', 'nl')
    end
  end


  def test_reuses_one_wiktapi_request_for_direct_translation_and_gloss_fallback
    entry_response = Net::HTTPOK.new('1.1', '200', 'OK')
    entry_response.instance_variable_set(:@read, true)
    entry_response.instance_variable_set(:@body, {
      entries: [{
        pos: 'verb', lang_code: 'fr', translations: [],
        senses: [{ glosses: ['to be'] }]
      }]
    }.to_json)
    memory_response = Net::HTTPOK.new('1.1', '200', 'OK')
    memory_response.instance_variable_set(:@read, true)
    memory_response.instance_variable_set(:@body, {
      responseStatus: 200, responseData: { translatedText: 'zijn' }
    }.to_json)

    wiktapi_requests = 0
    http = Object.new
    http.define_singleton_method(:request) do |request|
      if request.path.include?('/definitions') || request.path.include?('/translations')
        raise "Unexpected second WiktAPI endpoint: #{request.path}"
      end
      if request['Accept'] == 'application/json' && request.path.include?('/word/')
        wiktapi_requests += 1
        entry_response
      else
        memory_response
      end
    end

    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      assert_nil @fetcher.send(:fetch_wiktapi_translation, 'être', 'fr', 'nl')
      assert_equal 'zijn', @fetcher.send(:fetch_english_gloss_translation, 'être', 'fr', 'nl')
    end

    assert_equal 1, wiktapi_requests
  end

  def test_stops_calling_wiktapi_after_a_connection_failure
    request_count = 0
    Net::HTTP.stub(:start, lambda { |*_args, **_kwargs, &_block|
      request_count += 1
      raise SocketError, 'temporary DNS failure'
    }) do
      assert_nil @fetcher.send(:fetch_wiktapi_translation, 'être', 'fr', 'nl')
      assert_nil @fetcher.send(:fetch_wiktapi_translation, 'avoir', 'fr', 'nl')
      assert_nil @fetcher.send(:fetch_english_gloss_translation, 'être', 'fr', 'nl')
    end

    assert_equal 1, request_count
  end

end
