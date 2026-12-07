# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'tmpdir'
require 'yaml'

require_relative '../config/settings'

class SettingsAtomicSaveTest < Minitest::Test
  def setup
    @directory = Dir.mktmpdir('slovoklad-settings-')
    @config_path = File.join(@directory, 'settings.yml')
    @settings = Settings.allocate

    @settings.instance_variable_set(:@selected_marker_symbol, :cross)
    @settings.instance_variable_set(:@language, :nl)
    @settings.instance_variable_set(:@theme, :default)
    @settings.instance_variable_set(:@corner, :rounded)
    @settings.instance_variable_set(:@sounds, true)
    @settings.instance_variable_set(:@rotation_indicator_enabled, true)
    @settings.instance_variable_set(:@alternate_rows_enabled, true)
    @settings.instance_variable_set(:@mouse_focus_on_hover, false)
    @settings.instance_variable_set(:@last_opened_filename, nil)
    @settings.instance_variable_set(:@startup_screen_font_name, 'tubes.flf')
    @settings.instance_variable_set(:@startup_screen_use_custom_logo, true)
    @settings.instance_variable_set(:@custom_theme_name, nil)
    @settings.instance_variable_set(:@custom_theme_path, nil)
  end

  def teardown
    FileUtils.remove_entry(@directory) if @directory && File.exist?(@directory)
  end

  def test_replaces_existing_settings_file_with_complete_yaml
    File.write(@config_path, "incomplete: [")

    with_config_path do
      assert @settings.save
    end

    saved_data = YAML.safe_load(
      File.read(@config_path),
      permitted_classes: [Symbol],
      aliases: true
    )
    assert_equal :nl, saved_data[:language]
    assert_equal :cross, saved_data[:selected_marker]
    assert_empty temporary_settings_files
  end

  def test_failed_rename_preserves_existing_file_and_cleans_up_tempfile
    original_contents = "language: :en\n"
    File.write(@config_path, original_contents)

    with_config_path do
      File.stub(:rename, ->(*) { raise IOError, 'simulated rename failure' }) do
        refute @settings.save
      end
    end

    assert_equal original_contents, File.read(@config_path)
    assert_empty temporary_settings_files
  end

  def test_rejects_settings_file_larger_than_limit
    File.write(@config_path, 'x' * (Settings::MAX_SETTINGS_FILE_SIZE + 1))

    with_config_path do
      refute @settings.load
    end

    assert @settings.corrupt_on_load
  end

  def test_saved_settings_file_is_private_on_posix
    skip 'POSIX file permissions are not available on Windows' if Gem.win_platform?

    with_config_path do
      assert @settings.save
    end

    assert_equal 0o600, File.stat(@config_path).mode & 0o777
  end

  private

  def with_config_path
    original_path = AppConfig::CONFIG_FILE
    AppConfig.send(:remove_const, :CONFIG_FILE)
    AppConfig.const_set(:CONFIG_FILE, @config_path)
    yield
  ensure
    AppConfig.send(:remove_const, :CONFIG_FILE)
    AppConfig.const_set(:CONFIG_FILE, original_path)
  end

  def temporary_settings_files
    Dir.glob(File.join(@directory, '.settings.yml-*.tmp'))
  end
end
