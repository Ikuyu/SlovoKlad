# frozen_string_literal: true

require 'minitest/autorun'

$LOADED_FEATURES << 'native_audio.rb' unless $LOADED_FEATURES.include?('native_audio.rb')
require_relative '../audio/sound_manager'

class SoundManagerForcedPlaybackTest < Minitest::Test
  class FakeClip
    attr_reader :duration

    def initialize(_path)
      @duration = 0.25
    end
  end

  class FakeAudioSource
    attr_reader :played

    def initialize(_clip); end

    def play
      @played = true
    end
  end

  def setup
    @had_app_config = Object.const_defined?(:AppConfig)
    @old_app_config = Object.const_get(:AppConfig) if @had_app_config
    @had_cli_handler = Object.const_defined?(:CliHandler)
    @old_cli_handler = Object.const_get(:CliHandler) if @had_cli_handler
    @had_native_audio = Object.const_defined?(:NativeAudio)
    @old_native_audio = Object.const_get(:NativeAudio) if @had_native_audio

    Object.send(:remove_const, :AppConfig) if @had_app_config
    Object.send(:remove_const, :CliHandler) if @had_cli_handler
    Object.send(:remove_const, :NativeAudio) if @had_native_audio

    settings = Struct.new(:sounds).new(false)
    app_config = Class.new do
      define_singleton_method(:settings) { settings }
    end
    Object.const_set(:AppConfig, app_config)

    cli_handler = Class.new do
      define_singleton_method(:options) { { no_sounds: true } }
    end
    Object.const_set(:CliHandler, cli_handler)

    native_audio = Module.new
    native_audio.const_set(:Clip, FakeClip)
    native_audio.const_set(:AudioSource, FakeAudioSource)
    Object.const_set(:NativeAudio, native_audio)

    SoundManager.active_sources.clear
  end

  def teardown
    SoundManager.active_sources.clear
    Object.send(:remove_const, :AppConfig) if Object.const_defined?(:AppConfig)
    Object.send(:remove_const, :CliHandler) if Object.const_defined?(:CliHandler)
    Object.send(:remove_const, :NativeAudio) if Object.const_defined?(:NativeAudio)
    Object.const_set(:AppConfig, @old_app_config) if @had_app_config
    Object.const_set(:CliHandler, @old_cli_handler) if @had_cli_handler
    Object.const_set(:NativeAudio, @old_native_audio) if @had_native_audio
  end

  def test_forced_test_start_sound_plays_when_both_sound_switches_are_off
    clip = SoundManager.play(:start, force: true)

    assert_instance_of FakeClip, clip
    assert_instance_of FakeAudioSource, SoundManager.active_sources[:start]
    assert SoundManager.active_sources[:start].played
  end


  def test_test_completion_and_failure_sounds_play_when_both_sound_switches_are_off
    %i[finished failed].each do |type|
      clip = SoundManager.play(type)

      assert_instance_of FakeClip, clip, "#{type} should play while sounds are disabled"
      assert_instance_of FakeAudioSource, SoundManager.active_sources[type]
      assert SoundManager.active_sources[type].played
    end
  end

  def test_answer_sounds_remain_muted_when_both_sound_switches_are_off
    %i[right wrong].each do |type|
      assert_nil SoundManager.play(type)
      refute SoundManager.active_sources.key?(type)
    end
  end

  def test_ordinary_sound_remains_muted_when_sound_switches_are_off
    assert_nil SoundManager.play(:start)
    refute SoundManager.active_sources.key?(:start)
  end
end
