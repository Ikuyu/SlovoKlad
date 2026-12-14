# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'

# Detects the language of a short batch of terms through Google's public
# consumer Translate endpoint. The deck's stored language_code is not consulted.
class GoogleTranslateDeckLanguageDetector
  ENDPOINT = 'https://translate.googleapis.com/translate_a/t'
  MIN_TERMS = 3
  OPEN_TIMEOUT = 8
  READ_TIMEOUT = 20

  class DetectionError < StandardError
    attr_reader :retryable

    def initialize(message, retryable: false)
      super(message)
      @retryable = retryable
    end
  end

  def initialize(endpoint: ENDPOINT)
    @endpoint = endpoint
  end

  # Returns a normalized ISO language code, or nil when the result is unclear.
  def detect_language(terms:)
    words = Array(terms).map { |term| term.to_s.strip }.reject(&:empty?)
    return nil if words.length < MIN_TERMS

    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(
      client: 'dict-chrome-ex',
      sl: 'auto',
      tl: 'en',
      q: words.join(' ; ')
    )

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
      http.get(uri.request_uri)
    end
    unless response.is_a?(Net::HTTPSuccess)
      raise DetectionError.new("Language detection failed (HTTP #{response.code}).",
                               retryable: response.code.to_i == 429 || response.code.to_i >= 500)
    end

    document = JSON.parse(response.body.to_s)
    detected = if document.is_a?(Array) && document.first.is_a?(Array)
                 document.first[1]
               end
    code = detected.to_s.strip.downcase
    code = 'he' if code == 'iw'
    code.match?(/\A[a-z]{2,3}\z/) ? code : nil
  rescue JSON::ParserError => e
    raise DetectionError.new("Language detection returned invalid JSON: #{e.message}", retryable: true)
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError => e
    raise DetectionError.new("Language detection network error: #{e.message}", retryable: true)
  end
end
