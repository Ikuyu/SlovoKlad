# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'net/http'
require 'tmpdir'
require_relative '../models/composite_verb_lemma_validator'

class CompositeVerbLemmaValidatorTest < Minitest::Test
  class LanguageNames
    def language_name_for(_language)
      'Turkish'
    end
  end

  class Wikidata
    def usual_verb_lemmas?(language:, candidates:)
      candidates.to_h { |candidate| [candidate, candidate == 'bölmek'] }
    end

    def language_name_for(_language)
      'Turkish'
    end
  end

  class NullDBnary
    def usual_verb_lemmas?(language:, candidates:)
      candidates.to_h { |candidate| [candidate, false] }
    end
  end

  class Wiktionary
    def usual_verb_lemmas?(language:, candidates:)
      candidates.to_h { |candidate| [candidate, candidate == 'izin vermek'] }
    end
  end


  def test_dbnary_confirms_exact_canonical_verb_lemmas
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate('results' => { 'bindings' => [
        { 'verbForm' => { 'value' => 'dricka' } }
      ] })
    end
    captured_query = nil
    fake_http = Object.new
    fake_http.define_singleton_method(:request) do |request|
      captured_query = URI.decode_www_form(URI(request.uri.to_s).query).to_h.fetch('query')
      response
    end
    Dir.mktmpdir do |directory|
      lookup = DBnaryDerivedVerbLookup.new(cache_path: File.join(directory, 'dbnary.json'))
      Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
        assert_equal({ 'dricka' => true, 'dryck' => false },
                     lookup.usual_verb_lemmas?(language: 'sv', candidates: %w[dricka dryck]))
      end
    end
    assert_includes captured_query, 'GRAPH ?graph'
    assert_includes captured_query, 'lexinfo:partOfSpeech lexinfo:verb'
  end

  def test_dbnary_resolves_inflected_forms_from_verb_morphology
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate('results' => { 'bindings' => [
        { 'verbForm' => { 'value' => 'gick' }, 'lemmaForm' => { 'value' => 'gå' } }
      ] })
    end
    captured_query = nil
    fake_http = Object.new
    fake_http.define_singleton_method(:request) do |request|
      captured_query = URI.decode_www_form(URI(request.uri.to_s).query).to_h.fetch('query')
      response
    end
    Dir.mktmpdir do |directory|
      lookup = DBnaryDerivedVerbLookup.new(cache_path: File.join(directory, 'dbnary.json'))
      Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
        assert_equal({ 'gick' => 'gå' }, lookup.resolve_verb_lemmas(language: 'sv', candidates: ['gick']))
      end
    end
    assert_includes captured_query, 'ontolex:otherForm/ontolex:writtenRep'
    assert_includes captured_query, 'lexinfo:partOfSpeech lexinfo:verb'
    assert_includes captured_query, 'GRAPH ?graph'
  end

  def test_dbnary_returns_only_explicit_same_language_verb_derivations
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'results' => {
          'bindings' => [
            {
              'nounForm' => { 'value' => 'dryck' },
              'verbForm' => { 'value' => 'dricka' }
            }
          ]
        }
      )
    end
    captured_query = nil
    fake_http = Object.new
    fake_http.define_singleton_method(:request) do |request|
      captured_query = URI.decode_www_form(URI(request.uri.to_s).query).to_h.fetch('query')
      response
    end
    Dir.mktmpdir do |directory|
      lookup = DBnaryDerivedVerbLookup.new(cache_path: File.join(directory, 'dbnary.json'))
      Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
        assert_equal({ 'dryck' => ['dricka'] },
                     lookup.derived_verb_lemmas(language: 'sv', nouns: ['dryck']))
      end
    end
    assert_includes captured_query, 'dbnary:derivesFrom'
    refute_includes captured_query, 'dbnary:derivedFrom'
  end

  def test_dbnary_is_checked_before_wiktionary_and_confirmed_candidates_skip_wikidata
    wiktionary_calls = []
    wikidata_calls = []
    dbnary_calls = []
    wiktionary = Object.new
    wiktionary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      wiktionary_calls << candidates
      candidates.to_h { |candidate| [candidate, candidate == 'dricka'] }
    end
    wikidata = Object.new
    wikidata.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      wikidata_calls << candidates
      candidates.to_h { |candidate| [candidate, candidate == 'arbeta'] }
    end

    dbnary = Object.new
    dbnary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      dbnary_calls << candidates
      candidates.to_h { |candidate| [candidate, candidate == 'dricka'] }
    end
    validator = CompositeVerbLemmaValidator.new(wikidata: wikidata, wiktionary: wiktionary, dbnary: dbnary)
    result = validator.usual_verb_lemmas?(language: 'sv', candidates: %w[dricka arbeta dryck])

    assert_equal [%w[dricka arbeta dryck]], dbnary_calls
    assert_equal [%w[arbeta dryck]], wiktionary_calls
    assert_equal [%w[arbeta dryck]], wikidata_calls
    assert_equal ['dbnary-verb-lemmas'], result['dricka']
    assert_equal ['wikidata-verb-lemmas'], result['arbeta']
    refute result.key?('dryck')
  end

  def test_composite_uses_wiktionary_when_wikidata_has_no_lexeme
    validator = CompositeVerbLemmaValidator.new(wikidata: Wikidata.new, wiktionary: Wiktionary.new, dbnary: NullDBnary.new)

    result = validator.usual_verb_lemmas?(
      language: 'tr',
      candidates: ['bölmek', 'izin vermek', 'maliyet']
    )

    assert_equal ['wikidata-verb-lemmas'], result['bölmek']
    assert_equal ['wiktionary-verb-lemmas'], result['izin vermek']
    refute result.key?('maliyet')
  end

  def test_wiktionary_identifies_only_explicit_same_language_non_verbs
    pages = [
      {
        'title' => 'werk',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Noun===\nA noun entry.\n" } } }]
      },
      {
        'title' => 'blazen',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Noun===\nA noun entry.\n===Verb===\nA verb entry.\n" } } }]
      },
      {
        'title' => 'falsch',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==German==\n===Noun===\nA noun entry.\n" } } }]
      }
    ]
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => pages }) }
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      names = Object.new
      names.define_singleton_method(:language_name_for) { |_language| 'Dutch' }
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      result = validator.definitely_non_verb_lemmas?(
        language: 'nl',
        candidates: %w[werk blazen falsch missing]
      )

      assert_equal true, result['werk']
      assert_equal false, result['blazen']
      assert_equal false, result['falsch']
      assert_equal false, result['missing']
    end
  end

  def test_wiktionary_checks_language_verb_category_and_exact_page_title
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'query' => {
          'pages' => [
            { 'title' => 'izin vermek', 'categories' => [{ 'title' => 'Category:Turkish verbs' }] },
            { 'title' => 'maliyet', 'categories' => [{ 'title' => 'Category:Turkish nouns' }] },
            { 'title' => 'go', 'categories' => [{ 'title' => 'Category:Turkish verbs' }] }
          ]
        }
      )
    end
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }
    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)
      result = validator.usual_verb_lemmas?(
        language: 'tr',
        candidates: ['izin vermek', 'maliyet', 'goes']
      )

      assert_equal true, result['izin vermek']
      assert_equal false, result['maliyet']
      assert_equal false, result['goes']
    end
  end
  def test_wiktionary_can_confirm_when_wikidata_is_temporarily_unavailable
    unavailable_wikidata = Object.new
    unavailable_wikidata.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      raise LexicalValidationTemporaryError, 'Wikidata is temporarily unavailable.'
    end
    wiktionary = Object.new
    wiktionary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, true] }
    end

    validator = CompositeVerbLemmaValidator.new(
      wikidata: unavailable_wikidata,
      wiktionary: wiktionary,
      dbnary: NullDBnary.new
    )

    result = validator.usual_verb_lemmas?(language: 'en', candidates: ['be', 'go'])

    assert_equal ['wiktionary-verb-lemmas'], result['be']
    assert_equal ['wiktionary-verb-lemmas'], result['go']
  end

  def test_unconfirmed_candidates_remain_retryable_if_wikidata_is_unavailable
    unavailable_wikidata = Object.new
    unavailable_wikidata.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      raise LexicalValidationTemporaryError, 'Wikidata is temporarily unavailable.'
    end
    wiktionary = Object.new
    wiktionary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, candidate == 'be'] }
    end

    validator = CompositeVerbLemmaValidator.new(
      wikidata: unavailable_wikidata,
      wiktionary: wiktionary,
      dbnary: NullDBnary.new
    )

    result = validator.usual_verb_lemmas?(language: 'en', candidates: ['be', 'go'])
    assert_equal ['wiktionary-verb-lemmas'], result['be']
    refute result.key?('go')
  end


  def test_wiktionary_confirms_language_and_verb_section_without_categories
    pages = [
      {
        'title' => 'go',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==English==\n===Verb===\nA verb entry.\n===Noun===\nA noun entry.\n" } } }]
      },
      {
        'title' => 'work',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==English==\n===Noun===\nA noun entry.\n" } } }]
      },
      {
        'title' => 'falsch',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==German==\n===Verb===\nA verb entry.\n" } } }]
      }
    ]
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => pages }) }
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      english_names = Object.new
      english_names.define_singleton_method(:language_name_for) { |_language| 'English' }
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: english_names)
      result = validator.usual_verb_lemmas?(language: 'en', candidates: %w[go work falsch])

      assert_equal true, result['go']
      assert_equal false, result['work']
      assert_equal false, result['falsch']
    end
  end






  def test_target_language_edition_accepts_verb_under_its_single_localized_language_heading
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)

    assert validator.send(:has_single_language_verb_section?,
      "==Svenska==\n===Substantiv===\ntext\n===Verb===\natt göra\n"
    )
    assert validator.send(:has_single_language_verb_section?,
      "==Svenska==\n===Etymologi 1===\n====Verb====\ntext\n"
    )
    refute validator.send(:has_single_language_verb_section?,
      "==Svenska==\n===Substantiv===\ntext\n"
    )
    refute validator.send(:has_single_language_verb_section?,
      "==English==\n===Verb===\ntext\n==Svenska==\n===Verb===\ntext\n"
    )
  end

  def test_wiktionary_recognizes_nested_part_of_speech_sections
    pages = [
      {
        'title' => 'blazen',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Etymology 1===\n====Verb====\nblazen\n===Etymology 2===\n====Noun====\n" } } }]
      },
      {
        'title' => 'werk',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Etymology 1===\n====Noun====\n" } } }]
      },
      {
        'title' => 'falsch',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==German==\n===Etymology 1===\n====Verb====\n" } } }]
      }
    ]
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => pages }) }
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      names = Object.new
      names.define_singleton_method(:language_name_for) { |_language| 'Dutch' }
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      result = validator.usual_verb_lemmas?(language: 'nl', candidates: %w[blazen werk falsch])

      assert_equal true, result['blazen']
      assert_equal false, result['werk']
      assert_equal false, result['falsch']
    end
  end

  def test_keeps_wiktionary_confirmations_when_wikidata_is_temporarily_unavailable
    unavailable_wikidata = Object.new
    unavailable_wikidata.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      raise LexicalValidationTemporaryError, 'Wikidata is temporarily unavailable.'
    end
    partial_wiktionary = Object.new
    partial_wiktionary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, candidate == 'bölmek'] }
    end

    validator = CompositeVerbLemmaValidator.new(
      wikidata: unavailable_wikidata,
      wiktionary: partial_wiktionary,
      dbnary: NullDBnary.new
    )

    result = validator.usual_verb_lemmas?(language: 'tr', candidates: ['bölmek', 'maliyet'])

    assert_equal ['wiktionary-verb-lemmas'], result['bölmek']
    refute result.key?('maliyet')
  end

  def test_resolves_an_inflected_verb_form_to_a_confirmed_lemma
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'query' => {
          'pages' => [
            {
              'title' => 'ging',
              'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Verb===\n{{verb form of|nl|gaan}}\n" } } }]
            },
            {
              'title' => 'gaan',
              'categories' => [{ 'title' => 'Category:Dutch verbs' }],
              'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Verb===\n" } } }]
            }
          ]
        }
      )
    end
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }
    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      names = Object.new
      names.define_singleton_method(:language_name_for) { |_language| 'Dutch' }
      wikidata = Object.new
      wikidata.define_singleton_method(:usual_verb_lemmas?) { |language:, candidates:| candidates.to_h { |word| [word, false] } }
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      assert_equal({ 'ging' => 'gaan' }, validator.resolve_verb_lemmas(language: 'nl', candidates: ['ging']))
    end
  end

  def test_does_not_resolve_a_non_verb_inflection
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)
    assert_equal [], validator.send(:extract_verb_form_lemmas, '{{inflection of|tr|güzel||p=n}}', 'tr')
  end


  def test_composite_prefers_dbnary_morphology_before_wiktionary
    wiktionary_calls = []
    wiktionary = Object.new
    wiktionary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      wiktionary_calls << candidates
      candidates.to_h { |candidate| [candidate, candidate == 'gå'] }
    end
    wiktionary.define_singleton_method(:resolve_verb_lemmas) do |language:, candidates:|
      wiktionary_calls << candidates
      {}
    end
    dbnary = Object.new
    dbnary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, candidate == 'gå'] }
    end
    dbnary.define_singleton_method(:resolve_verb_lemmas) do |language:, candidates:|
      { 'gick' => 'gå' }
    end
    validator = CompositeVerbLemmaValidator.new(wiktionary: wiktionary, dbnary: dbnary)

    result = validator.resolve_verb_lemmas(language: 'sv', candidates: ['gick'])

    assert_equal({ lemma: 'gå', source_ids: ['dbnary-verb-lemmas'] }, result['gick'])
    assert_empty wiktionary_calls
  end

  def test_composite_resolves_inflected_form_and_reports_dictionary_provenance
    wikidata = Object.new
    wikidata.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, false] }
    end
    wiktionary = Object.new
    wiktionary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, candidate == 'gaan'] }
    end
    wiktionary.define_singleton_method(:resolve_verb_lemmas) do |language:, candidates:|
      { 'ging' => 'gaan' }
    end
    validator = CompositeVerbLemmaValidator.new(wikidata: wikidata, wiktionary: wiktionary, dbnary: NullDBnary.new)

    result = validator.resolve_verb_lemmas(language: 'nl', candidates: ['ging', 'liep'])

    assert_equal({ lemma: 'gaan', source_ids: ['wiktionary-verb-lemmas'] }, result['ging'])
    refute result.key?('liep')
  end


  def test_does_not_accept_a_verb_form_page_as_a_canonical_lemma
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'query' => {
          'pages' => [{
            'title' => 'ging',
            'categories' => [{ 'title' => 'Category:Dutch verbs' }],
            'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Verb===\n{{verb form of|nl|gaan}}\n" } } }]
          }]
        }
      )
    end
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }
    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      names = Object.new
      names.define_singleton_method(:language_name_for) { |_language| 'Dutch' }
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      result = validator.usual_verb_lemmas?(language: 'nl', candidates: ['ging'])
      assert_equal false, result['ging']
    end
  end


  def test_broad_verb_classification_accepts_explicit_inflected_verb_forms
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'query' => {
          'pages' => [{
            'title' => 'ging',
            'categories' => [{ 'title' => 'Category:Dutch verbs' }],
            'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\\n===Verb===\\n{{verb form of|nl|gaan}}\\n" } } }]
          }]
        }
      )
    end
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }
    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      names = Object.new
      names.define_singleton_method(:language_name_for) { |_language| 'Dutch' }
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      result = validator.verb_candidates?(language: 'nl', candidates: ['ging'])
      assert_equal true, result['ging']
    end
  end

  def test_parses_documented_named_language_and_positional_lemma_form
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)
    assert_equal ['gehen'], validator.send(:extract_verb_form_lemmas, '{{verb form of|lang=de|gehen||3|s|pres}}', 'de')
  end

  def test_inflection_of_requires_verb_part_of_speech
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)
    assert_equal ['gehen'], validator.send(:extract_verb_form_lemmas, '{{inflection of|de|gehen||3|s|pres|p=v}}', 'de')
    assert_equal [], validator.send(:extract_verb_form_lemmas, '{{inflection of|de|gehen||nom|p=n}}', 'de')
  end


  def test_marks_unconfirmed_candidates_retryable_when_one_source_is_down
    unavailable_wikidata = Object.new
    unavailable_wikidata.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      raise LexicalValidationTemporaryError, 'Wikidata temporarily unavailable.'
    end
    partial_wiktionary = Object.new
    partial_wiktionary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, candidate == 'bölmek'] }
    end
    validator = CompositeVerbLemmaValidator.new(wikidata: unavailable_wikidata, wiktionary: partial_wiktionary, dbnary: NullDBnary.new)

    result = validator.usual_verb_lemmas?(language: 'tr', candidates: ['bölmek', 'maliyet'])

    assert_equal ['wiktionary-verb-lemmas'], result['bölmek']
    assert_instance_of LexicalValidationPartialResult, result
    assert_match(/Wikidata temporarily unavailable/, result.retryable_error)
  end


  def test_language_name_lookup_outage_is_retryable_for_languages_without_a_fallback_name
    unavailable_names = Object.new
    unavailable_names.define_singleton_method(:language_name_for) do |_language|
      raise LexicalValidationTemporaryError, 'Language metadata unavailable.'
    end
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: unavailable_names)

    error = assert_raises(LexicalValidationTemporaryError) do
      validator.usual_verb_lemmas?(language: 'xx', candidates: ['example'])
    end
    assert_match(/Language metadata unavailable/, error.message)
  end


  def test_resolves_wiktionary_form_using_the_supplied_iso_code_without_wikidata
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'query' => {
          'pages' => [{
            'title' => 'went',
            'revisions' => [{ 'slots' => { 'main' => { 'content' => "==English==\n===Verb===\n{{verb form of|eng|go}}\n" } } }]
          }]
        }
      )
    end
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }
    names = Object.new
    names.define_singleton_method(:language_name_for) { |_language| 'English' }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      assert_equal({ 'went' => 'go' }, validator.resolve_verb_lemmas(language: 'eng', candidates: ['went']))
    end
  end

  def test_wikidata_returns_all_iso_codes_for_a_language
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'results' => {
          'bindings' => [
            { 'code' => { 'value' => 'en' } },
            { 'code' => { 'value' => 'eng' } }
          ]
        }
      )
    end
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WikidataVerbLemmaValidator.new
      assert_equal %w[en eng], validator.language_codes_for('eng')
    end
  end

  def test_recognizes_shared_verb_inflection_templates_and_prefixed_language_templates
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)
    assert_equal ['go'], validator.send(:extract_verb_form_lemmas, '{{past participle of|en|go}}', 'en')
    assert_equal ['parler'], validator.send(:extract_verb_form_lemmas, '{{fr-past of|parler}}', 'fr')
    assert_equal [], validator.send(:extract_verb_form_lemmas, '{{feminine singular of|fr|parler}}', 'fr')
  end


  def test_parses_verb_form_templates_with_nested_template_arguments
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)

    assert_equal ['gehen'], validator.send(
      :extract_verb_form_lemmas,
      '{{verb form of|de|gehen|t={{l|de|gehen}}}}',
      'de'
    )
  end

  def test_does_not_split_template_arguments_on_pipes_inside_wikilinks
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)

    assert_equal ['gehen'], validator.send(
      :extract_verb_form_lemmas,
      '{{verb form of|de|[[gehen|gehen]]|t=to go}}',
      'de'
    )
  end









  def test_wikidata_splits_large_candidate_sets_into_bounded_language_neutral_batches
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate('results' => { 'bindings' => [] })
    end
    calls = 0
    fake_http = Object.new
    fake_http.define_singleton_method(:request) do |_request|
      calls += 1
      response
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WikidataVerbLemmaValidator.new
      candidates = (1..51).map { |index| "candidate-#{index}" }
      result = validator.usual_verb_lemmas?(language: 'nl', candidates: candidates)

      assert_equal 3, calls
      assert_equal 51, result.length
      assert result.values.all? { |confirmed| confirmed == false }
    end
  end

  def test_wiktionary_language_registry_works_when_wikidata_is_rate_limited
    metadata = Net::HTTPOK.allocate
    metadata.define_singleton_method(:body) do
      JSON.generate('expandtemplates' => { 'wikitext' => JSON.generate('sv' => 'Swedish') })
    end
    pages = [
      { 'title' => 'göra', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\n" } } }] }
    ]
    page_response = Net::HTTPOK.allocate
    page_response.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => pages }) }
    limited = Net::HTTPTooManyRequests.allocate
    limited.define_singleton_method(:code) { '429' }
    limited.define_singleton_method(:body) { '' }

    Net::HTTP.stub(:start, lambda do |host, _port, **_options, &block|
      fake_http = Object.new
      fake_http.define_singleton_method(:request) do |request|
        if host == 'query.wikidata.org'
          limited
        elsif request.path.include?('expandtemplates')
          metadata
        else
          page_response
        end
      end
      block.call(fake_http)
    end) do
      validator = WiktionaryVerbLemmaValidator.new
      result = validator.usual_verb_lemmas?(language: 'sv', candidates: ['göra'])
      assert_equal true, result['göra']
    end
  end

  def test_wiktionary_retries_rate_limited_requests_using_retry_after
    limited = Net::HTTPTooManyRequests.allocate
    limited.define_singleton_method(:code) { '429' }
    limited.define_singleton_method(:[]) { |_header| '1' }
    success = Net::HTTPOK.allocate
    success.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => [] }) }
    responses = [limited, success]
    calls = 0
    fake_http = Object.new
    fake_http.define_singleton_method(:request) do |_request|
      response = responses.fetch(calls)
      calls += 1
      response
    end
    delays = []
    validator = WiktionaryVerbLemmaValidator.new
    validator.define_singleton_method(:wait_for_wiktionary_request_slot) {}
    validator.define_singleton_method(:sleep) { |seconds| delays << seconds }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      result = validator.send(:fetch_pages, ['candidate'])
      assert_equal [], result.dig('query', 'pages')
    end

    assert_equal 2, calls
    assert_equal [1.0], delays
  end

  def test_wiktionary_confirms_infinitive_marked_and_particle_verb_phrases
    pages = [
      { 'title' => 'att', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Particle===\n# Used to indicate the infinitive form of a verb.\n" } } }] },
      { 'title' => 'göra', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\n" } } }] },
      { 'title' => 'vänta', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\n" } } }] },
      { 'title' => 'på', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Preposition===\n" } } }] },
      { 'title' => 'komma', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\n" } } }] },
      { 'title' => 'ner', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Adverb===\n" } } }] },
      { 'title' => 'smyga', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\n" } } }] },
      { 'title' => 'sig', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Pronoun===\n" } } }] },
      { 'title' => 'vara', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\n" } } }] },
      { 'title' => 'tyst', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Adjective===\n" } } }] },
      { 'title' => 'hus', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Noun===\n" } } }] }
    ]
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => pages }) }
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }
    names = Object.new
    names.define_singleton_method(:language_name_for) { |_language| 'Swedish' }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      result = validator.usual_verb_lemmas?(
        language: 'sv',
        candidates: ['att göra', 'att vänta på', 'att komma ner', 'smyga sig', 'vara tyst', 'att hus']
      )
      assert_equal true, result['att göra']
      assert_equal true, result['att vänta på']
      assert_equal true, result['att komma ner']
      assert_equal true, result['smyga sig']
      assert_equal true, result['vara tyst']
      assert_equal false, result['att hus']
    end
  end

  def test_wiktionary_confirms_infinitive_marker_phrases_from_dictionary_evidence
    pages = [
      {
        'title' => 'att',
        'revisions' => [{
          'slots' => { 'main' => { 'content' => "==Swedish==\n===Particle===\n# Used before an infinitive.\n" } }
        }]
      },
      {
        'title' => 'göra',
        'revisions' => [{
          'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\nInfinitive: göra\n" } }
        }]
      },
      {
        'title' => 'hus',
        'revisions' => [{
          'slots' => { 'main' => { 'content' => "==Swedish==\n===Noun===\nA noun entry.\n" } }
        }]
      },
      {
        'title' => 'falsch',
        'revisions' => [{
          'slots' => { 'main' => { 'content' => "==German==\n===Verb===\nA verb entry.\n" } }
        }]
      }
    ]
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => pages }) }
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }
    names = Object.new
    names.define_singleton_method(:language_name_for) { |_language| 'Swedish' }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      result = validator.usual_verb_lemmas?(
        language: 'sv',
        candidates: ['att göra', 'att hus', 'att falsch']
      )

      assert_equal true, result['att göra']
      assert_equal false, result['att hus']
      assert_equal false, result['att falsch']
    end
  end

  def test_wiktionary_accepts_reflexive_and_copular_verb_phrases
    pages = [
      { 'title' => 'zich', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Pronoun===\n" } } }] },
      { 'title' => 'aankleden', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Verb===\n" } } }] },
      { 'title' => 'ziek', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Adjective===\n" } } }] },
      { 'title' => 'zijn', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Dutch==\n===Verb===\n" } } }] },
      { 'title' => 'att', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Particle===\n# Used before an infinitive.\n" } } }] },
      { 'title' => 'göra', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\n" } } }] }
    ]
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => pages }) }
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      names = Object.new
      names.define_singleton_method(:language_name_for) { |language| language == 'nl' ? 'Dutch' : 'Swedish' }
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      dutch = validator.usual_verb_lemmas?(language: 'nl', candidates: ['zich aankleden', 'ziek zijn'])
      swedish = validator.usual_verb_lemmas?(language: 'sv', candidates: ['att göra'])

      assert_equal true, dutch['zich aankleden']
      assert_equal true, dutch['ziek zijn']
      assert_equal true, swedish['att göra']
    end
  end

  def test_wiktionary_checks_swedish_hebrew_and_persian_verb_lemmas
    pages = [
      { 'title' => 'göra', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Swedish==\n===Verb===\n" } } }] },
      { 'title' => 'לכתוב', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Hebrew==\n===Verb===\n" } } }] },
      { 'title' => 'کردن', 'revisions' => [{ 'slots' => { 'main' => { 'content' => "==Persian==\n===Verb===\n" } } }] }
    ]
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { JSON.generate('query' => { 'pages' => pages }) }
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      names = Object.new
      names.define_singleton_method(:language_name_for) do |language|
        { 'sv' => 'Swedish', 'he' => 'Hebrew', 'fa' => 'Persian' }[language]
      end
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)

      assert_equal({ 'göra' => true }, validator.usual_verb_lemmas?(language: 'sv', candidates: ['göra']))
      assert_equal({ 'לכתוב' => true }, validator.usual_verb_lemmas?(language: 'he', candidates: ['לכתוב']))
      assert_equal({ 'کردن' => true }, validator.usual_verb_lemmas?(language: 'fa', candidates: ['کردن']))
    end
  end

  def test_wiktionary_continues_exact_lemma_checks_when_iso_alias_lookup_is_temporarily_unavailable
    names = Object.new
    names.define_singleton_method(:language_name_for) { |_language| 'Dutch' }
    names.define_singleton_method(:language_codes_for) do |_language|
      raise WikidataTemporaryError, 'Wikidata ISO aliases temporarily unavailable.'
    end
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'query' => {
          'pages' => [{
            'title' => 'gaan',
            'revisions' => [{
              'slots' => { 'main' => { 'content' => "==Dutch==\n===Verb===\nA verb entry.\n" } }
            }]
          }]
        }
      )
    end
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      assert_equal({ 'gaan' => true }, validator.usual_verb_lemmas?(language: 'nl', candidates: ['gaan']))
    end
  end

  def test_composite_recovers_a_derived_verb_from_a_noun_translation
    wikidata = Object.new
    wikidata.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, false] }
    end
    wikidata.define_singleton_method(:derived_verb_lemmas) do |language:, nouns:|
      { 'dryck' => ['dricka'] }
    end
    wiktionary = Object.new
    wiktionary.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |candidate| [candidate, candidate == 'dricka'] }
    end
    validator = CompositeVerbLemmaValidator.new(wikidata: wikidata, wiktionary: wiktionary, dbnary: NullDBnary.new)

    result = validator.resolve_verb_lemmas(language: 'sv', candidates: ['dryck'])

    assert_equal(
      { lemma: 'dricka', source_ids: ['wikidata-derived-lexeme', 'wiktionary-verb-lemmas'] },
      result['dryck']
    )
  end

  def test_wikidata_queries_same_language_verb_lexemes_derived_from_nouns
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'results' => {
          'bindings' => [
            { 'nounText' => { 'value' => 'dryck' }, 'verb' => { 'value' => 'dricka' } }
          ]
        }
      )
    end
    captured_path = nil
    fake_http = Object.new
    fake_http.define_singleton_method(:request) do |request|
      captured_path = request.path
      response
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WikidataVerbLemmaValidator.new
      result = validator.derived_verb_lemmas(language: 'sv', nouns: ['dryck'])

      assert_equal({ 'dryck' => ['dricka'] }, result)
      decoded_query = URI.decode_www_form(URI.parse("https://example.test#{captured_path}").query).to_h.fetch('query')
      assert_includes decoded_query, 'wdt:P5191'
      assert_includes decoded_query, 'wikibase:lexicalCategory wd:Q1084'
      assert_includes decoded_query, 'wikibase:lexicalCategory wd:Q24905'
    end
  end

  def test_wiktionary_collects_linked_lexemes_for_later_language_and_pos_validation
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'query' => {
          'pages' => [{
            'title' => 'dryck',
            'revisions' => [{
              'slots' => {
                'main' => {
                  'content' => "==Swedish==\n===Noun===\nA drink.\n====Derived terms====\n* [[dricka]]\n* [[dryckesglas|dryckesglas]]\n===Related terms===\n* [[anotherword]]\n==English==\n===Derived terms===\n* [[foreignword]]\n"
                }
              }
            }]
          }]
        }
      )
    end
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }
    names = Object.new
    names.define_singleton_method(:language_name_for) { |_language| 'Swedish' }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: names)
      result = validator.resolve_derived_verb_lemmas(language: 'sv', nouns: ['dryck'])

      assert_equal ['dricka', 'dryckesglas', 'anotherword', 'foreignword'], result['dryck']
    end
  end


  def test_wiktionary_extracts_language_tagged_lexical_link_templates
    validator = WiktionaryVerbLemmaValidator.new(language_name_lookup: LanguageNames.new)
    links = validator.send(
      :linked_lexemes,
      "====Besläktade ord====\\n* {{l|sv|dricka}}\\n* {{m|sv|dryckjom}}\\n* {{l|no|drikke}}\\n",
      language_codes: ['sv']
    )

    assert_equal %w[dricka dryckjom], links
  end

  def test_derived_verb_lookup_uses_the_target_language_wiktionary_edition
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate(
        'query' => {
          'pages' => [{
            'title' => 'dryck',
            'revisions' => [{
              'slots' => {
                'main' => {
                  'content' => "==Svenska==\n===Substantiv===\nBesläktade ord: [[dricka]]\n"
                }
              }
            }]
          }]
        }
      )
    end
    requested_host = nil
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda do |host, _port, **_options, &block|
      requested_host = host
      block.call(fake_http)
    end) do
      validator = WiktionaryVerbLemmaValidator.new
      result = validator.resolve_derived_verb_lemmas(language: 'sv', nouns: ['dryck'])

      assert_equal ['dricka'], result['dryck']
      assert_equal 'sv.wiktionary.org', requested_host
    end
  end

end
