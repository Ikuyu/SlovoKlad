# frozen_string_literal: true

# Bounds execution time for regular expressions supplied by users.
module RegexSafety
  USER_REGEX_TIMEOUT = 0.25
  MAX_USER_REGEX_PATTERN_BYTES = 16 * 1024
  USER_REGEX_OPERATION_TIMEOUT = 10.0

  class OperationTimeout < StandardError; end

  def regex_operation_deadline
    Process.clock_gettime(Process::CLOCK_MONOTONIC) + USER_REGEX_OPERATION_TIMEOUT
  end

  def check_regex_operation_deadline!(deadline)
    return if deadline.nil?
    return if Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline

    raise OperationTimeout, 'Regular expression operation exceeded its time limit.'
  end

  def build_user_regex(pattern, flags = 0, timeout: USER_REGEX_TIMEOUT)
    source = pattern.to_s
    if source.bytesize > MAX_USER_REGEX_PATTERN_BYTES
      raise RegexpError, 'Regular expression exceeds the 16 KiB pattern limit.'
    end

    Regexp.new(source, flags, timeout: timeout)
  end

  def notify_regex_timeout
    message = 'Regular expression took too long; operation cancelled.'
    trigger_statusbar_message(message) if respond_to?(:trigger_statusbar_message)
  end
end
