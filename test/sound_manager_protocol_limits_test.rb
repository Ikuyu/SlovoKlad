# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'stringio'

$LOADED_FEATURES << 'native_audio.rb' unless $LOADED_FEATURES.include?('native_audio.rb')
require_relative '../audio/sound_manager'

class SoundManagerProtocolLimitsTest < Minitest::Test
  def test_persistent_speech_rejects_text_over_the_limit_before_starting_worker
    text = 'a' * (SoundManager::MAX_PERSISTENT_SPEECH_TEXT_CHARS + 1)

    error = assert_raises(ArgumentError) do
      SoundManager.send(
        :execute_say,
        text,
        command: 'persistent: python worker.py',
        lang: 'en'
      )
    end

    assert_equal 'speech_text_too_long', error.message
    refute SoundManager.speaking?
  end

  def test_worker_response_line_is_bounded
    io = StringIO.new("12345678901\n")

    assert_raises(IOError) do
      SoundManager.send(:read_persistent_worker_line, io, 10)
    end
  end

  def test_worker_response_line_accepts_a_line_within_the_limit
    io = StringIO.new("{\"ok\":true}\n")

    assert_equal "{\"ok\":true}\n", SoundManager.send(:read_persistent_worker_line, io, 20)
  end

  def test_total_worker_output_is_bounded_across_multiple_lines
    io = StringIO.new("not json\nnot json\n")
    log = StringIO.new

    SoundManager.stub(:persistent_worker_log, log) do
      assert_raises(IOError) do
        SoundManager.send(:read_persistent_response, io, "not json\n", 16)
      end
    end
  end
end
