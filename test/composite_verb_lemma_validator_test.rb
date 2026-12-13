# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'net/http'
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

  class Wiktionary
    def usual_verb_lemmas?(language:, candidates:)
      candidates.to_h { |candidate| [candidate, candidate == 'izin vermek'] }
    end
  end

  def test_composite_uses_wiktionary_when_wikidata_has_no_lexeme
    tdk = Object.new
    tdk.define_singleton_method(:usual_verb_lemmas?) { |language:, candidates:| candidates.to_h { |word| [word, false] } }
    validator = CompositeVerbLemmaValidator.new(wikidata: Wikidata.new, wiktionary: Wiktionary.new, tdk: tdk)

    result = validator.usual_verb_lemmas?(
      language: 'tr',
      candidates: ['bölmek', 'izin vermek', 'maliyet']
    )

    assert_equal ['wikidata-verb-lemmas'], result['bölmek']
    assert_equal ['wiktionary-verb-lemmas'], result['izin vermek']
    refute result.key?('maliyet')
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

    tdk = Object.new
    tdk.define_singleton_method(:usual_verb_lemmas?) { |language:, candidates:| candidates.to_h { |word| [word, false] } }
    validator = CompositeVerbLemmaValidator.new(
      wikidata: unavailable_wikidata,
      wiktionary: wiktionary,
      tdk: tdk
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
      wiktionary: wiktionary
    )

    error = assert_raises(LexicalValidationTemporaryError) do
      validator.usual_verb_lemmas?(language: 'en', candidates: ['be', 'go'])
    end
    assert_match(/Wikidata is temporarily unavailable/, error.message)
  end


  def test_wiktionary_confirms_language_and_verb_section_without_categories
    pages = [
      {
        'title' => 'go',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==English==\\n===Verb===\\nA verb entry.\\n===Noun===\\nA noun entry.\\n" } } }]
      },
      {
        'title' => 'work',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==English==\\n===Noun===\\nA noun entry.\\n" } } }]
      },
      {
        'title' => 'falsch',
        'revisions' => [{ 'slots' => { 'main' => { 'content' => "==German==\\n===Verb===\\nA verb entry.\\n" } } }]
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



  def test_tdk_confirms_exact_turkish_headword_with_verb_meaning
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      JSON.generate([
        { 'madde' => 'göstermek', 'anlamlarListe' => [{ 'fiil' => '1' }] },
        { 'madde' => 'gösterme', 'anlamlarListe' => [{ 'fiil' => '0' }] }
      ])
    end
    fake_http = Object.new
    captured_queries = []
    fake_http.define_singleton_method(:request) do |request|
      captured_queries << URI.decode_www_form(URI(request.path).query).to_h['ara']
      response
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      validator = TdkTurkishVerbLemmaValidator.new
      result = validator.usual_verb_lemmas?(language: 'tr', candidates: ['göstermek', 'gösterme'])

      assert_equal true, result['göstermek']
      assert_equal false, result['gösterme']
      assert_equal %w[göstermek gösterme].sort, captured_queries.sort
    end
  end

  def test_composite_uses_tdk_for_turkish_when_wiktionary_does_not_confirm
    wikidata = Object.new
    wikidata.define_singleton_method(:usual_verb_lemmas?) { |language:, candidates:| candidates.to_h { |word| [word, false] } }
    wiktionary = Object.new
    wiktionary.define_singleton_method(:usual_verb_lemmas?) { |language:, candidates:| candidates.to_h { |word| [word, false] } }
    tdk = Object.new
    tdk.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      candidates.to_h { |word| [word, word == 'göstermek'] }
    end

    validator = CompositeVerbLemmaValidator.new(wikidata: wikidata, wiktionary: wiktionary, tdk: tdk)
    result = validator.usual_verb_lemmas?(language: 'tr', candidates: ['göstermek', 'maliyet'])

    assert_equal ['tdk-turkish-dictionary'], result['göstermek']
    refute result.key?('maliyet')
  end

end
