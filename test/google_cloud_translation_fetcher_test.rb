# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/google_cloud_translation_fetcher'

class GoogleCloudTranslationFetcherTest < Minitest::Test
  def response(payload = nil, status: '200', message: 'OK', **payload_keywords)
    payload ||= payload_keywords
    result = Net::HTTPResponse::CODE_TO_OBJ.fetch(status).new('1.1', status, message)
    result.instance_variable_set(:@read, true)
    result.instance_variable_set(:@body, JSON.generate(payload))
    result
  end

  def http_stub(responses, requests)
    http = Object.new
    http.define_singleton_method(:request) do |request|
      requests << request
      responses.shift || raise('Unexpected extra Google API request')
    end
    http
  end

  def test_requires_an_api_key
    fetcher = GoogleCloudTranslationFetcher.new(api_key: '')
    error = assert_raises(ArgumentError) { fetcher.validate_language!('nl') }
    assert_includes error.message, 'GOOGLE_CLOUD_TRANSLATE_API_KEY'
  end

  def test_validates_target_language_with_google_languages_endpoint
    languages = response(data: { languages: [{ language: 'nl' }] })
    requests = []
    http = http_stub([languages], requests)

    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      fetcher = GoogleCloudTranslationFetcher.new(api_key: 'test-key')
      assert_equal 'nl', fetcher.validate_language!('nl')
    end

    assert_equal 'GET', requests.first.method
    assert_equal 'test-key', requests.first['X-Goog-Api-Key']
  end

  def test_translates_directly_before_using_english_as_an_intermediate_language
    languages = response(data: { languages: [{ language: 'nl' }] })
    direct = response(data: { translations: [{ translatedText: 'zijn' }, { translatedText: 'avoir' }] })
    english = response(data: { translations: [{ translatedText: 'to have' }] })
    via_english = response(data: { translations: [{ translatedText: 'hebben' }] })
    requests = []
    http = http_stub([languages, direct, english, via_english], requests)

    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      fetcher = GoogleCloudTranslationFetcher.new(api_key: 'test-key')
      verbs = [Struct.new(:infinitive).new('être'), Struct.new(:infinitive).new('avoir')]
      assert_equal({ 'être' => 'zijn', 'avoir' => 'hebben' },
                   fetcher.fetch_meanings(verbs, source_language: 'fr', target_language: 'nl'))
    end

    assert_equal %w[GET POST POST POST], requests.map(&:method)
    assert_equal 'fr', JSON.parse(requests[1].body)['source']
    assert_equal 'nl', JSON.parse(requests[1].body)['target']
    assert_equal 'fr', JSON.parse(requests[2].body)['source']
    assert_equal 'en', JSON.parse(requests[2].body)['target']
    assert_equal 'en', JSON.parse(requests[3].body)['source']
    assert_equal 'nl', JSON.parse(requests[3].body)['target']
  end

  def test_omits_empty_or_unchanged_translation_results
    languages = response(data: { languages: [{ language: 'nl' }] })
    direct = response(data: { translations: [{ translatedText: 'ser' }] })
    english = response(data: { translations: [{ translatedText: 'ser' }] })
    requests = []
    http = http_stub([languages, direct, english], requests)

    Net::HTTP.stub(:start, ->(*_args, **_kwargs, &block) { block.call(http) }) do
      fetcher = GoogleCloudTranslationFetcher.new(api_key: 'test-key')
      verbs = [Struct.new(:infinitive).new('ser')]
      assert_equal({}, fetcher.fetch_meanings(verbs, source_language: 'es', target_language: 'nl'))
    end
  end
end
