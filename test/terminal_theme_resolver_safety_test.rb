# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../config/terminal_theme_resolver'

class TerminalThemeResolverSafetyTest < Minitest::Test
  def setup
    @resolver = TerminalThemeResolver.new
  end

  def test_terminal_response_is_capped_at_64_kibibytes
    response = +''
    chunk = 'x' * (TerminalThemeResolver::MAX_RESPONSE_BYTES + 1024)

    keep_reading = @resolver.send(:append_response_chunk, response, chunk)

    refute keep_reading
    assert_equal TerminalThemeResolver::MAX_RESPONSE_BYTES, response.bytesize
  end

  def test_terminal_response_accepts_chunks_below_the_limit
    response = +''
    chunk = "\e]10;#112233\a"

    keep_reading = @resolver.send(:append_response_chunk, response, chunk)

    assert keep_reading
    assert_equal chunk, response
  end
end
