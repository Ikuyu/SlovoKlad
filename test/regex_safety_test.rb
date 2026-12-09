# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../controllers/concerns/search_input_handler'

class RegexSafetyTest < Minitest::Test
  Card = Struct.new(:term, :context, :meaning)
  Deck = Struct.new(:cards)
  Source = Struct.new(:decks)
  Subject = Struct.new(:sources)
  Library = Struct.new(:subjects)

  class SearchHarness
    include SearchInputHandler

    attr_reader :library

    def initialize(cards)
      @library = Library.new([
        Subject.new([
          Source.new([Deck.new(cards)])
        ])
      ])
    end

    def build_user_regex(pattern, flags = 0)
      super(pattern, flags, timeout: 0.001)
    end
  end

  def test_user_regex_uses_the_configured_timeout
    harness = Object.new
    harness.extend(RegexSafety)

    assert_equal RegexSafety::USER_REGEX_TIMEOUT, harness.build_user_regex('example').timeout
  end

  def test_user_regex_rejects_oversized_patterns_before_compilation
    harness = Object.new
    harness.extend(RegexSafety)
    oversized_pattern = 'a' * (RegexSafety::MAX_USER_REGEX_PATTERN_BYTES + 1)

    error = assert_raises(RegexpError) do
      harness.build_user_regex(oversized_pattern)
    end
    assert_match(/16 KiB pattern limit/, error.message)
  end

  def test_regex_operation_deadline_is_enforced
    harness = Object.new
    harness.extend(RegexSafety)
    expired_deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1

    assert_raises(RegexSafety::OperationTimeout) do
      harness.check_regex_operation_deadline!(expired_deadline)
    end
  end

  def test_global_replace_cancels_when_total_operation_deadline_expires
    first = Card.new('aaa', '', '')
    harness = SearchHarness.new([first])
    harness.define_singleton_method(:regex_operation_deadline) do
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1
    end

    result = harness.execute_global_replace_all(
      'a',
      'matched',
      case_sensitive: true,
      regex_mode: true
    )

    assert_equal false, result
    assert_equal 'aaa', first.term
  end

  def test_user_regex_timeout_is_enforced
    harness = Object.new
    harness.extend(RegexSafety)
    regex = harness.build_user_regex('^(a|aa)+$', 0, timeout: 0.001)

    assert_raises(Regexp::TimeoutError) do
      regex.match?('a' * 100_000 + '!')
    end
  end

  def test_timed_out_global_replace_does_not_partially_mutate_library
    first = Card.new('aaa', '', '')
    malicious_term = ('a' * 100_000) + '!'
    second = Card.new(malicious_term, '', '')
    harness = SearchHarness.new([first, second])

    result = harness.execute_global_replace_all(
      '^(a|aa)+$',
      'matched',
      case_sensitive: true,
      regex_mode: true
    )

    assert_equal false, result
    assert_equal 'aaa', first.term
    assert_same malicious_term, second.term
  end
end
