# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'json'
require_relative '../models/cloudflare_ai_context_generator'

class CloudflareAiContextGeneratorTest < Minitest::Test
  def response(status, body)
    klass = status.to_i.between?(200, 299) ? Net::HTTPOK : Net::HTTPTooManyRequests
    object = klass.allocate
    object.define_singleton_method(:body) { body }
    object.define_singleton_method(:code) { status.to_s }
    object
  end

  def test_sends_batch_to_cloudflare_with_three_to_ten_word_instruction
    captured = nil
    body = JSON.generate(result: { response: JSON.generate(contexts: [
      { id: 'card-1', context: 'The little dog sleeps beside the warm fireplace.' }
    ]) })
    build_response = ->(status, response_body) { response(status, response_body) }
    http = Object.new
    http.define_singleton_method(:request) do |request|
      captured = request
      build_response.call(200, body)
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(http) }) do
      generator = CloudflareAiContextGenerator.new(account_id: 'account', api_token: 'secret')
      result = generator.generate_many(
        language: 'en',
        entries: [{ id: 'card-1', term: 'dog', meaning: 'a domesticated animal' }]
      )

      assert_equal 'The little dog sleeps beside the warm fireplace.', result['card-1']
      assert_equal 'Bearer secret', captured['Authorization']
      assert_includes captured.path, '/accounts/account/ai/run/'
      payload = JSON.parse(captured.body)
      assert_includes payload['messages'][0]['content'], '3 to 10 words'
      assert_equal({ 'enable_thinking' => false }, payload['chat_template_kwargs'])
      assert_equal({ 'type' => 'json_object' }, payload['response_format'])
    end
  end

  def test_returns_short_context_text_for_service_level_validation
    body = JSON.generate(result: { response: JSON.generate(contexts: [
      { id: '1', context: 'Too short sentence.' }
    ]) })
    build_response = ->(status, response_body) { response(status, response_body) }
    http = Object.new
    http.define_singleton_method(:request) { |_request| build_response.call(200, body) }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(http) }) do
      generator = CloudflareAiContextGenerator.new(account_id: 'a', api_token: 'b')
      result = generator.generate_many(
        language: 'en',
        entries: [{ id: '1', term: 'cat', meaning: 'animal' }]
      )
      assert_equal 'Too short sentence.', result['1']
    end
  end

  def test_reports_daily_quota_as_a_blocking_quota_error
    body = JSON.generate(errors: [{ message: 'Daily neuron quota exhausted.' }])
    build_response = ->(status, response_body) { response(status, response_body) }
    http = Object.new
    http.define_singleton_method(:request) { |_request| build_response.call(429, body) }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(http) }) do
      generator = CloudflareAiContextGenerator.new(account_id: 'a', api_token: 'b')
      error = assert_raises(CloudflareAiContextGenerator::GenerationError) do
        generator.generate_many(language: 'en', entries: [{ id: '1', term: 'cat', meaning: 'animal' }])
      end
      assert_equal true, error.quota_exhausted
      assert_equal true, error.retryable
    end
  end

  def test_requires_credentials
    generator = CloudflareAiContextGenerator.new(account_id: '', api_token: '')
    error = assert_raises(CloudflareAiContextGenerator::GenerationError) do
      generator.generate_many(language: 'en', entries: [{ id: '1', term: 'cat', meaning: 'animal' }])
    end
    assert_includes error.message, 'CLOUDFLARE_ACCOUNT_ID'
  end
end
