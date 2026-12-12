# frozen_string_literal: true

require 'minitest/autorun'
require 'ostruct'
require_relative '../models/argos_translation_fetcher'

class ArgosTranslationFetcherTest < Minitest::Test
  def test_validates_language_codes_without_a_cloud_service
    fetcher = ArgosTranslationFetcher.new(python: 'python3')
    assert_equal 'nl', fetcher.validate_language!('NL')
    assert_raises(ArgumentError) { fetcher.validate_language!('../nl') }
  end

  def test_sends_infinitives_to_local_argos_and_returns_translations
    fetcher = ArgosTranslationFetcher.new(python: 'python3')
    verbs = [OpenStruct.new(infinitive: 'hablar'), OpenStruct.new(infinitive: 'comer')]
    status = OpenStruct.new(success?: true)
    captured = nil

    Open3.stub(:capture3, lambda { |python, script, stdin_data:|
      captured = [python, script, JSON.parse(stdin_data)]
      [JSON.generate(translations: { 'hablar' => 'Spreken.', 'comer' => 'ETEN' }), '', status]
    }) do
      assert_equal({ 'hablar' => 'spreken', 'comer' => 'eten' },
                   fetcher.fetch_meanings(verbs, source_language: 'es', target_language: 'nl'))
    end

    assert_equal 'python3', captured[0]
    assert_equal 'es', captured[2]['source']
    assert_equal 'nl', captured[2]['target']
    assert_equal %w[hablar comer], captured[2]['words']
  end

  def test_reports_local_model_setup_errors
    fetcher = ArgosTranslationFetcher.new(python: 'python3')
    status = OpenStruct.new(success?: false)

    Open3.stub(:capture3, ->(*) { ['', 'No Argos model is available.', status] }) do
      error = assert_raises(IOError) do
        fetcher.fetch_meanings([OpenStruct.new(infinitive: 'hablar')], source_language: 'es', target_language: 'nl')
      end
      assert_includes error.message, 'No Argos model is available.'
    end
  end
end
