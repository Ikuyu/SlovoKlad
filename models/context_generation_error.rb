# frozen_string_literal: true

# Provider-neutral error contract for context-generation adapters.
class ContextGenerationError < StandardError
  attr_reader :retryable, :quota_exhausted, :http_status

  def initialize(message, retryable: false, quota_exhausted: false, http_status: nil)
    super(message)
    @retryable = retryable
    @quota_exhausted = quota_exhausted
    @http_status = http_status
  end
end
