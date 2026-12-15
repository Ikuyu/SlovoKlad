# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require_relative 'context_generation_error'

# Cloudflare Workers AI adapter for generating short example contexts.
# The deck-processing workflow is deliberately kept outside this provider.
class CloudflareAiContextGenerator
  MODEL = '@cf/zai-org/glm-4.7-flash'
  ENDPOINT = 'https://api.cloudflare.com/client/v4'
  BATCH_SIZE = 10
  OPEN_TIMEOUT = 10
  READ_TIMEOUT = 90

  class GenerationError < ContextGenerationError; end

  def initialize(account_id: ENV['CLOUDFLARE_ACCOUNT_ID'],
                 api_token: ENV['CLOUDFLARE_API_TOKEN'],
                 model: MODEL, endpoint: ENDPOINT)
    @account_id = account_id.to_s.strip
    @api_token = api_token.to_s.strip
    @model = model
    @endpoint = endpoint
  end

  def configured?
    !@account_id.empty? && !@api_token.empty?
  end

  # Verify that the credentials can actually invoke the configured Workers AI model.
  # This deliberately uses a tiny request and does not generate or save any deck data.
  def validate_credentials!
    raise GenerationError, 'Both Cloudflare Account ID and API token are required.' unless configured?

    uri = URI("#{@endpoint}/accounts/#{URI.encode_www_form_component(@account_id)}/ai/run/#{@model}")
    payload = {
      messages: [{ role: 'user', content: 'Reply with OK.' }],
      max_completion_tokens: 1,
      chat_template_kwargs: { enable_thinking: false }
    }
    request = Net::HTTP::Post.new(uri)
    request['Authorization'] = "Bearer #{@api_token}"
    request['Content-Type'] = 'application/json'
    request.body = JSON.generate(payload)

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 10, read_timeout: 20) { |http| http.request(request) }
    return true if response.is_a?(Net::HTTPSuccess)

    document = JSON.parse(response.body.to_s) rescue {}
    message = extract_error_message(document, response.body)
    raise GenerationError.new(
      "Cloudflare credentials could not be verified (HTTP #{response.code}): #{message}",
      retryable: response.code.to_i == 429 || response.code.to_i >= 500,
      http_status: response.code.to_i
    )
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError => e
    raise GenerationError.new("Could not verify Cloudflare credentials: #{e.message}", retryable: true)
  end

  # entries: [{ id:, term:, meaning: }]. Returns { id => context }.
  # Each request contains several cards to keep request overhead low.
  def generate_many(language:, entries:)
    items = Array(entries)
    return {} if items.empty?

    unless configured?
      raise GenerationError,
            'Cloudflare AI is not configured. Set CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN.'
    end

    results = {}
    items.each_slice(BATCH_SIZE) do |batch|
      response = request_contexts(language, batch)
      response.each do |item|
        id = item['id'].to_s
        context = item['context'].to_s.strip
        next unless batch.any? { |entry| entry[:id].to_s == id }

        # Keep malformed/incorrect-length text so the service can report why
        # individual entries were rejected instead of losing that information here.
        results[id] = context
      end
    end
    results
  end

  private

  def request_contexts(language, entries)
    uri = URI("#{@endpoint}/accounts/#{URI.encode_www_form_component(@account_id)}/ai/run/#{@model}")
    cards = entries.map do |entry|
      { id: entry[:id].to_s, term: entry[:term].to_s, meaning: entry[:meaning].to_s }
    end
    system_prompt = [
      'You write natural, grammatically correct example sentences for language learners.',
      "Write every sentence in the language identified by ISO 639-1 code: #{language}.",
      'Use the supplied meaning to choose the intended sense of each term.',
      'Each context must be exactly one short sentence containing its term; inflected forms are allowed.',
      'Each sentence must contain 3 to 10 words; aim for 5 to 7 words.',
      'Count words separated by spaces, not characters or punctuation.',
      'Never return a fragment or a sentence with fewer than 3 words or more than 10 words, even if it seems complete.',
      'Do not translate the term, explain it, or add any commentary.',
      'Return only valid JSON in this exact shape: {"contexts":[{"id":"...","context":"..."}]}.',
      'Return one context for every supplied id, and do not invent or change ids.'
    ].join(' ')

    payload = {
      messages: [
        { role: 'system', content: system_prompt },
        { role: 'user', content: JSON.generate(cards) }
      ],
      max_completion_tokens: [entries.length * 45, 256].max,
      temperature: 0.4,
      # GLM-4.7-Flash enables reasoning by default. Disable it so the
      # completion budget is spent on the requested learner contexts.
      chat_template_kwargs: { enable_thinking: false },
      response_format: { type: 'json_object' }
    }

    request = Net::HTTP::Post.new(uri)
    request['Authorization'] = "Bearer #{@api_token}"
    request['Content-Type'] = 'application/json'
    request.body = JSON.generate(payload)

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
      http.request(request)
    end

    document = JSON.parse(response.body.to_s)
    unless response.is_a?(Net::HTTPSuccess)
      message = extract_error_message(document, response.body)
      quota = message.match?(/daily.{0,40}(?:neuron|quota|limit)|(?:quota|neuron).{0,40}(?:exhaust|exceed|limit)|exceeded.{0,30}(?:daily )?allocation/i)
      retryable = quota || response.code.to_i == 429 || response.code.to_i >= 500
      raise GenerationError.new(
        "Cloudflare AI request failed (HTTP #{response.code}): #{message}",
        retryable: retryable,
        quota_exhausted: quota,
        http_status: response.code.to_i
      )
    end

    parse_contexts(extract_model_text(document))
  rescue JSON::ParserError => e
    raise GenerationError.new("Cloudflare AI returned an invalid response: #{e.message}.", retryable: true)
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError => e
    raise GenerationError.new("Cloudflare AI network error: #{e.message}", retryable: true)
  end

  def extract_model_text(document)
    result = document.is_a?(Hash) ? (document['result'] || document) : {}
    text = result['response']
    if text.to_s.empty? && result['choices'].is_a?(Array)
      text = result.dig('choices', 0, 'message', 'content')
    end
    text.to_s
  end

  def parse_contexts(text)
    cleaned = text.to_s.strip
    if cleaned.empty?
      raise GenerationError.new(
        'Cloudflare AI returned an empty completion. Generation stopped to avoid repeating the same failed request.',
        retryable: false
      )
    end
    cleaned = cleaned.sub(/\A\x60{3}(?:json)?\s*/i, '').sub(/\s*\x60{3}\z/, '')
    document = JSON.parse(cleaned)
    contexts = document.is_a?(Hash) ? document['contexts'] : nil
    raise JSON::ParserError, 'Expected a contexts array.' unless contexts.is_a?(Array)

    contexts.select { |item| item.is_a?(Hash) }
  end

  def extract_error_message(document, fallback)
    errors = document.is_a?(Hash) ? document['errors'] : nil
    details = Array(errors).filter_map { |error| error['message'] if error.is_a?(Hash) }
    details.empty? ? fallback.to_s[0, 500] : details.join('; ')
  end

  def valid_context?(context)
    return false if context.empty? || context.match?(/[\r\n]/)

    words = context.scan(/[\p{L}\p{M}\p{N}]+(?:['’][\p{L}\p{M}]+)*/)
    words.length.between?(3, 10)
  end
end
