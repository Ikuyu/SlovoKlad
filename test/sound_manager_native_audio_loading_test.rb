# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require_relative '../audio/sound_manager'

class SoundManagerNativeAudioLoadingTest < Minitest::Test
  def setup
    SoundManager.instance_variable_set(:@shutting_down, false)
    SoundManager.instance_variable_set(:@speaking, false)
    SoundManager.instance_variable_set(:@pending_speech, nil)
    @had_native_audio = Object.const_defined?(:NativeAudio)
    @old_native_audio = Object.const_get(:NativeAudio) if @had_native_audio
    Object.send(:remove_const, :NativeAudio) if @had_native_audio

    @had_unavailable_flag = SoundManager.instance_variable_defined?(:@native_audio_unavailable)
    @old_unavailable_flag = SoundManager.instance_variable_get(:@native_audio_unavailable)
    SoundManager.remove_instance_variable(:@native_audio_unavailable) if @had_unavailable_flag
  end

  def teardown
    Object.send(:remove_const, :NativeAudio) if Object.const_defined?(:NativeAudio)
    Object.const_set(:NativeAudio, @old_native_audio) if @had_native_audio

    SoundManager.remove_instance_variable(:@native_audio_unavailable) if SoundManager.instance_variable_defined?(:@native_audio_unavailable)
    SoundManager.instance_variable_set(:@native_audio_unavailable, @old_unavailable_flag) if @had_unavailable_flag
    SoundManager.instance_variable_set(:@speaking, false)
  end

  def test_missing_native_extension_is_reported_once_and_does_not_raise
    attempts = 0

    _, warning = capture_io do
      SoundManager.stub(:require, lambda { |name|
        attempts += 1
        raise LoadError, "cannot load such file -- #{name}"
      }) do
        refute SoundManager.send(:native_audio_available?)
        refute SoundManager.send(:native_audio_available?)
      end
    end

    assert_equal 1, attempts
    assert_match(/Audio playback unavailable:/, warning)
    refute SoundManager.speaking?
  end

  def test_persistent_speech_does_not_start_when_native_extension_is_unavailable
    SoundManager.stub(:require, ->(_name) { raise LoadError, 'native extension unavailable' }) do
      capture_io do
        result = SoundManager.send(
          :execute_say,
          'hello',
          command: 'persistent: ruby worker.rb'
        )

        assert_nil result
        refute SoundManager.speaking?
        refute SoundManager.instance_variable_defined?(:@persistent_io)
      end
    end
  end
end
