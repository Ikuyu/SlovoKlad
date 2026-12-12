# frozen_string_literal: true

require 'json'
require 'cgi'
require 'net/http'
require 'uri'

# Translates verb infinitives with Google Cloud Translation Basic (v2).
# Set GOOGLE_CLOUD_TRANSLATE_API_KEY in the environment before running imports.
class GoogleCloudTranslationFetcher
  API_URL = 'https://translation.googleapis.com/language/translate/v2'
  LANGUAGES_URL = 'https://translation.googleapis.com/language/translate/v2/languages'
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad; verb meaning import)'
  BATCH_SIZE = 128
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 20

  def initialize(api_key: ENV['GOOGLE_CLOUD_TRANSLATE_API_KEY'])
    @api_key = api_key.to_s.strip
    @validated_languages = {}
    @translation_cache = {}
  end

  def validate_language!(language_code)
    code = normalize_code(language_code)
    raise ArgumentError, 'Meaning language code must be a valid ISO language code.' unless code.match?(/\\A[a-z]{2,3}(?:-[a-z0-9]{2,8})*\\z/)
    raise ArgumentError, 'Google Cloud Translation API key is missing. Set GOOGLE_CLOUD_TRANSLATE_API_KEY.' if @api_key.empty?
    return code if @validated_languages[code]

    uri = URI(LANGUAGES_URL)
    uri.query = URI.encode_www_form(target: code)
    payload = request_json(uri, Net::HTTP::Get.new(uri))
    supported = Array(payload.dig('data', 'languages')).any? { |language| language['language'].to_s.casecmp?(code) }
    raise ArgumentError, "Google Cloud Translation does not support meaning language '#{code}'." unless supported

    @validated_languages[code] = true
    code
  end

  # Translate direct source→target first. Missing results are retried source→English
  # and then English→target, all through the same Google service.
  def fetch_meanings(verbs, source_language:, target_language:)
    target = normalize_code(target_language)
    source = normalize_code(source_language)
    validate_language!(target)
    words = Array(verbs).map { |verb| verb.infinitive.to_s.strip }.reject(&:empty?).uniq
    return {} if words.empty?

    direct = translate_batch(words, source, target)
    missing = words.reject { |word| usable_translation?(direct[word], word) }
    return words.each_with_object({}) { |word, result| result[word] = direct[word] if usable_translation?(direct[word], word) } if missing.empty?

    english = translate_batch(missing, source, 'en')
    english_candidates = missing.each_with_object({}) do |word, result|
      value = english[word]
      result[word] = value if usable_translation?(value, word)
    end
    second_pass = translate_batch(english_candidates.values.uniq, 'en', target)
    words.each_with_object({}) do |word, result|
      direct_value = direct[word]
      if usable_translation?(direct_value, word)
        result[word] = direct_value
      elsif (gloss = english_candidates[word]) && usable_translation?(second_pass[gloss], gloss)
        result[word] = second_pass[gloss]
      end
    end
  end

  private

  def translate_batch(texts, source, target)
    result = {}
    texts.each_slice(BATCH_SIZE) do |batch|
      key = [source, target, batch]
      cached = @translation_cache[key]
      unless cached
        uri = URI(API_URL)
        request = Net::HTTP::Post.new(uri)
        request['Content-Type'] = 'application/json; charset=utf-8'
        request.body = JSON.generate(q: batch, source: source, target: target, format: 'text')
        payload = request_json(uri, request)
        translations = Array(payload.dig('data', 'translations'))
        raise IOError, 'Google Cloud Translation returned an unexpected response.' unless translations.length == batch.length
        cached = batch.zip(translations.map { |item| clean_translation(item['translatedText']) }).to_h
        @translation_cache[key] = cached
      end
      result.merge!(cached)
    end
    result
  end

  def request_json(uri, request)
    request['X-Goog-Api-Key'] = @api_key
    request['User-Agent'] = USER_AGENT
    request['Accept'] = 'application/json'
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
      http.request(request)
    end
    unless response.is_a?(Net::HTTPSuccess)
      detail = begin
        JSON.parse(response.body).dig('error', 'message')
      rescue JSON::ParserError
        nil
      end
      raise IOError, "Google Cloud Translation request failed (HTTP #{response.code})#{": #{detail}" if detail}."
    end

    payload = JSON.parse(response.body)
    raise IOError, "Google Cloud Translation API error: #{payload.dig('error', 'message')}" if payload['error']
    payload
  rescue JSON::ParserError
    raise IOError, 'Google Cloud Translation returned invalid JSON.'
  end

  def clean_translation(value)
    CGI.unescapeHTML(value.to_s.gsub(/<[^>]*>/, '')).strip
  end

  def usable_translation?(translation, original)
    value = translation.to_s.strip
    !value.empty? && !value.casecmp?(original.to_s.strip)
  end

  def normalize_code(value)
    value.to_s.strip.downcase
  end
end
