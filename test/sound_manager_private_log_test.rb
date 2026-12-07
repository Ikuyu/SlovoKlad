# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'

# SoundManager only needs the native extension when playback methods are called.
$LOADED_FEATURES << 'native_audio.rb' unless $LOADED_FEATURES.include?('native_audio.rb')
require_relative '../audio/sound_manager'

class SoundManagerPrivateLogTest < Minitest::Test
  def teardown
    log = SoundManager.instance_variable_get(:@persistent_worker_log)
    log.close! if log && !log.closed?
    SoundManager.instance_variable_set(:@persistent_worker_log, nil)
    SoundManager.instance_variable_set(:@persistent_worker_log_path, nil)
    SoundManager.instance_variable_set(:@shutting_down, false)
  end

  def test_worker_log_uses_a_unique_private_temporary_file
    log = SoundManager.send(:persistent_worker_log)

    assert File.file?(log.path)
    refute_equal File.join(Dir.tmpdir, "slovoklad-tts-worker-#{Process.pid}.log"), log.path
    assert log.sync
    assert_equal 0, File.stat(log.path).mode & 0o077 unless Gem.win_platform?
  end

  def test_shutdown_removes_worker_log
    log = SoundManager.send(:persistent_worker_log)
    path = log.path

    assert SoundManager.shutdown
    refute File.exist?(path)
  end
end
