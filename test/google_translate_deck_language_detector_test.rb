# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require_relative '../models/google_translate_deck_language_detector'

class GoogleTranslateDeckLanguageDetectorTest < Minitest::Test
  def test_detects_language_from_a_batch_of_terms
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { '[["apple hand arm light water","nl"]]' }
    http = Object.new
    captured = nil
    http.define_singleton_method(:get) do |path|
      captured = path
      response
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(http) }) do
      detector = GoogleTranslateDeckLanguageDetector.new
      assert_equal 'nl', detector.detect_language(terms: %w[appel hand arm licht water])
      query = URI.decode_www_form(URI("https://example.test#{captured}").query).to_h
      assert_equal 'auto', query['sl']
      assert_equal 'en', query['tl']
      assert_equal 'appel ; hand ; arm ; licht ; water', query['q']
    end
  end

  def test_does_not_guess_from_fewer_than_five_terms
    http = Object.new
    http.define_singleton_method(:get) { |_path| flunk 'No HTTP request should be made' }

    Net::HTTP.stub(:start, ->(*) { flunk 'No HTTP request should be made' }) do
      detector = GoogleTranslateDeckLanguageDetector.new
      assert_nil detector.detect_language(terms: %w[one two three four])
    end
  end

  def test_normalizes_google_hebrew_language_alias
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) { '[["translation","iw"]]' }
    http = Object.new
    http.define_singleton_method(:get) { |_path| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(http) }) do
      detector = GoogleTranslateDeckLanguageDetector.new
      assert_equal 'he', detector.detect_language(terms: %w[שלום תודה בבקשה כן לא])
    end
  end
end
