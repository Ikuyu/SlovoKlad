# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'tmpdir'
require 'fileutils'
require_relative '../audio/tts/engine_registry'

class EngineRegistryAtomicConfigTest < Minitest::Test
  def with_engine_root
    Dir.mktmpdir('slovoklad-engine-config-') do |directory|
      Tts::EngineRegistry.stub(:engine_root, directory) { yield directory }
    end
  end

  def test_writes_complete_yaml_configuration
    with_engine_root do |directory|
      result = Tts::EngineRegistry.update_configuration('silero', 'engine' => 'silero', 'voice' => 'xenia')

      assert_equal true, result
      assert_equal({ 'engine' => 'silero', 'voice' => 'xenia' }, Tts::EngineRegistry.configuration('silero'))
      assert File.file?(File.join(directory, '.slovoklad-engine.yml'))
    end
  end

  def test_replaces_existing_configuration
    with_engine_root do |directory|
      path = File.join(directory, '.slovoklad-engine.yml')
      File.write(path, "engine: old\nvoice: old-voice\n")

      result = Tts::EngineRegistry.update_configuration('silero', 'engine' => 'silero', 'voice' => 'xenia')

      assert_equal true, result
      assert_equal({ 'engine' => 'silero', 'voice' => 'xenia' }, Tts::EngineRegistry.configuration('silero'))
      assert_empty Dir.glob(File.join(directory, '.slovoklad-engine-*'))
    end
  end

  def test_failed_rename_preserves_existing_configuration_and_cleans_temp_file
    with_engine_root do |directory|
      path = File.join(directory, '.slovoklad-engine.yml')
      File.write(path, "engine: old\n")

      File.stub(:rename, ->(_source, _destination) { raise Errno::EACCES }) do
        assert_raises(Errno::EACCES) do
          Tts::EngineRegistry.update_configuration('silero', 'engine' => 'new')
        end
      end

      assert_equal "engine: old\n", File.read(path)
      assert_empty Dir.glob(File.join(directory, '.slovoklad-engine-*'))
    end
  end

  def test_rejects_configuration_file_larger_than_limit
    with_engine_root do |directory|
      path = File.join(directory, '.slovoklad-engine.yml')
      File.write(path, 'x' * (Tts::EngineRegistry::MAX_CONFIGURATION_FILE_SIZE + 1))

      error = assert_raises(RuntimeError) do
        Tts::EngineRegistry.configuration('silero')
      end

      assert_includes error.message, 'maximum supported size of 1 MiB'
    end
  end

  def test_rejects_non_mapping_configuration
    with_engine_root do |directory|
      path = File.join(directory, '.slovoklad-engine.yml')
      File.write(path, "- unexpected\\n")

      error = assert_raises(RuntimeError) do
        Tts::EngineRegistry.configuration('silero')
      end

      assert_includes error.message, 'must contain a YAML mapping'
    end
  end

  def test_saved_configuration_is_private_on_posix
    skip 'POSIX permissions are not available on Windows' if Gem.win_platform?

    with_engine_root do |directory|
      Tts::EngineRegistry.update_configuration('silero', 'engine' => 'silero')
      mode = File.stat(File.join(directory, '.slovoklad-engine.yml')).mode & 0o777

      assert_equal 0o600, mode
    end
  end
end
