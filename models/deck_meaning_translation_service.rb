# frozen_string_literal: true

require 'cgi'
require 'json'
require 'net/http'
require 'uri'
require_relative 'google_translate_deck_language_detector'

# Fills empty deck-card meanings using Google Translate without lexical validation.
# The same service is used by the CLI and the deck context menu.
class DeckMeaningTranslationService
  SAMPLE_SIZE = 5
  MIN_LANGUAGE_SAMPLE_SIZE = GoogleTranslateDeckLanguageDetector::MIN_TERMS
  REQUEST_INTERVAL = 0.35

  class TranslationError < StandardError; end
  class QuotaError < TranslationError; end

  def initialize(provider: 'endpoint', api_key: nil, language_detector: GoogleTranslateDeckLanguageDetector.new)
    @provider = provider.to_s
    @api_key = api_key.to_s
    @language_detector = language_detector
    @last_request_at = nil
  end

  def fill_library(library, target_decks: nil, on_progress: nil)
    library_decks = Array(library.subjects).flat_map do |subject|
      Array(subject.sources).flat_map { |source| Array(source.decks) }
    end
    decks = target_decks.nil? ? library_decks : Array(target_decks)
    cards = decks.flat_map { |deck| Array(deck.cards) }
    library_cards = library_decks.flat_map { |deck| Array(deck.cards) }
    tasks = cards.select { |card| card.meaning.to_s.strip.empty? }
    return { target_language: nil, translated: 0, skipped: cards.length, failed: 0, quota_exhausted: false } if tasks.empty?

    examples = library_cards.filter_map do |card|
      value = card.meaning.to_s.strip
      value unless value.empty?
    end.uniq.first(SAMPLE_SIZE)

    raise TranslationError, 'No existing meanings are available to detect the target language.' if examples.empty?

    if examples.length < MIN_LANGUAGE_SAMPLE_SIZE
      raise TranslationError, "At least #{MIN_LANGUAGE_SAMPLE_SIZE} existing meanings are required to detect the target language."
    end

    target_language = detect_target_language(examples)
    raise TranslationError, 'Google Translate could not determine the target language from the existing meanings.' if target_language.nil? || target_language.empty?

    stats = { target_language: target_language, translated: 0, skipped: cards.length - tasks.length,
              failed: 0, quota_exhausted: false }
    tasks.each_with_index do |card, index|
      begin
        translated = translate(card.term.to_s, target_language)
        if translated.to_s.strip.empty?
          stats[:failed] += 1
        elsif card.meaning.to_s.strip.empty?
          card.meaning = translated
          stats[:translated] += 1
        else
          stats[:skipped] += 1
        end
      rescue QuotaError
        stats[:quota_exhausted] = true
        stats[:failed] += tasks.length - index
        break
      rescue StandardError
        stats[:failed] += 1
      ensure
        on_progress.call(index + 1, tasks.length) if on_progress
      end
    end
    stats
  end

  private

  def detect_target_language(examples)
    attempts = 0
    begin
      @language_detector.detect_language(terms: examples)
    rescue LanguageDetectionError => e
      if e.retryable && attempts.zero?
        attempts += 1
        sleep(0.5)
        retry
      end
      raise TranslationError, e.message
    end
  end

  def translate(text, target)
    if @provider == 'cloud_api'
      cloud_translate(text, target)['translatedText'].to_s.then { |value| CGI.unescapeHTML(value).strip }
    else
      document = google_request(text, target, 'auto')
      segments = document.is_a?(Array) ? document[0] : nil
      Array(segments).filter_map { |segment| segment[0] if segment.is_a?(Array) && segment[0].is_a?(String) }.join.strip
    end
  end

  def cloud_translate(text, target)
    raise TranslationError, 'Google Cloud Translation API key is missing.' if @api_key.strip.empty?

    uri = URI('https://translation.googleapis.com/language/translate/v2')
    uri.query = URI.encode_www_form('key' => @api_key)
    request = Net::HTTP::Post.new(uri)
    request['Content-Type'] = 'application/json'
    request['Accept'] = 'application/json'
    request.body = JSON.generate(q: [text], target: target, format: 'text')
    document = perform_request(uri, request)
    translation = document.dig('data', 'translations', 0)
    raise TranslationError, 'Google Cloud Translation API returned an unexpected response.' unless translation.is_a?(Hash)

    translation
  end

  def google_request(text, target, source)
    uri = URI('https://translate.googleapis.com/translate_a/single')
    uri.query = URI.encode_www_form(
      'client' => 'gtx', 'sl' => source, 'tl' => target, 'dt' => 't', 'q' => text
    )
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/json'
    request['User-Agent'] = 'Mozilla/5.0 (compatible; SlovoKlad/1.0)'
    perform_request(uri, request)
  end

  def perform_request(uri, request)
    if @last_request_at
      wait = REQUEST_INTERVAL - (Process.clock_gettime(Process::CLOCK_MONOTONIC) - @last_request_at)
      sleep(wait) if wait.positive?
    end
    @last_request_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 30) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      body = response.body.to_s
      if response.code.to_i == 429 || body.match?(/quota|rate.?limit|daily.?limit/i)
        raise QuotaError, "Google Translate quota or rate limit was reached (HTTP #{response.code})."
      end
      raise TranslationError, "Google Translate request failed (HTTP #{response.code})."
    end

    JSON.parse(response.body)
  rescue JSON::ParserError
    raise TranslationError, 'Google Translate returned an invalid response.'
  rescue Timeout::Error, SocketError, SystemCallError => e
    raise TranslationError, "Google Translate is temporarily unavailable: #{e.message}"
  end
end
