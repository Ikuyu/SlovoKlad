# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'tmpdir'
require 'fileutils'
require 'yaml'
require_relative '../audio/tts/engine_registry'

class EngineRegistryTest < Minitest::Test
  Registry = Tts::EngineRegistry

  def normalized(path)
    path.tr('\\\\', '/')
  end

  def test_windows_uses_local_app_data
    root = Registry.data_root(
      platform: 'x64-mingw-ucrt',
      windows: true,
      env: { 'LOCALAPPDATA' => 'C:/Users/Ada/AppData/Local' },
      home: 'C:/Users/Ada'
    )

    assert_equal 'C:/Users/Ada/AppData/Local/SlovoKlad/tts', normalized(root)
  end

  def test_windows_falls_back_to_user_profile
    root = Registry.data_root(
      platform: 'x64-mingw-ucrt',
      windows: true,
      env: {},
      home: 'C:/Users/Ada'
    )

    assert_equal 'C:/Users/Ada/AppData/Local/SlovoKlad/tts', normalized(root)
  end

  def test_macos_uses_application_support
    root = Registry.data_root(
      platform: 'arm64-darwin',
      windows: false,
      env: {},
      home: '/Users/ada'
    )

    assert_equal '/Users/ada/Library/Application Support/SlovoKlad/tts', root
  end

  def test_linux_uses_xdg_data_home
    root = Registry.data_root(
      platform: 'x86_64-linux',
      windows: false,
      env: { 'XDG_DATA_HOME' => '/mnt/data/user-data' },
      home: '/home/ada'
    )

    assert_equal '/mnt/data/user-data/SlovoKlad/tts', root
  end

  def test_linux_falls_back_to_local_share
    root = Registry.data_root(
      platform: 'x86_64-linux',
      windows: false,
      env: {},
      home: '/home/ada'
    )

    assert_equal '/home/ada/.local/share/SlovoKlad/tts', root
  end

  def test_engine_root_rejects_unknown_engine
    error = assert_raises(ArgumentError) { Registry.engine_root('unknown') }
    assert_match(/Unknown TTS engine/, error.message)
  end

  def test_update_configuration_creates_directory_and_merges_values
    Dir.mktmpdir('slovoklad-tts-test') do |root|
      Registry.stub(:data_root, root) do
        Registry.update_configuration('piper', 'voice' => 'en_US-lessac-medium')
        Registry.update_configuration('piper', 'language' => 'en_US')

        config_path = File.join(root, 'piper', '.slovoklad-engine.yml')
        assert File.file?(config_path)
        assert_equal(
          { 'voice' => 'en_US-lessac-medium', 'language' => 'en_US' },
          YAML.safe_load_file(config_path, permitted_classes: [], aliases: false)
        )
      end
    end
  end

  def test_configuration_returns_empty_hash_when_not_installed
    Dir.mktmpdir('slovoklad-tts-test') do |root|
      Registry.stub(:data_root, root) do
        assert_equal({}, Registry.configuration('kokoro'))
      end
    end
  end
end
