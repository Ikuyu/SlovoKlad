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
    validator = CompositeVerbLemmaValidator.new(wikidata: Wikidata.new, wiktionary: Wiktionary.new)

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
end
