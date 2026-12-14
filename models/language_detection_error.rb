# frozen_string_literal: true

# Provider-neutral error contract for deck-language detection adapters.
class LanguageDetectionError < StandardError
  attr_reader :retryable

  def initialize(message, retryable: false)
    super(message)
    @retryable = retryable
  end
end
