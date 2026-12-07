# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'json'
require 'minitest/mock'

# These persistence tests do not exercise ZIP or SQLite functionality.
$LOADED_FEATURES << 'zip.rb'
$LOADED_FEATURES << 'sqlite3.rb'
require_relative '../models/library'

# Minimal settings adapter for Library#open; the test does not load the TUI config.
module AppConfig
  def self.settings
    @settings ||= Struct.new(:last_opened_filename) do
      def save
        true
      end
    end.new
  end
end

class LibraryAtomicSaveTest < Minitest::Test
  def with_directory
    Dir.mktmpdir('slovoklad persistence ') { |directory| yield directory }
  end

  def test_save_replaces_an_existing_library
    with_directory do |directory|
      path = File.join(directory, 'bibliotheek.json')
      File.write(path, '{"subjects": [{"name": "old"}]}')

      assert_equal true, Library.new([]).save(path)
      assert_equal({ 'subjects' => [] }, JSON.parse(File.read(path)))
      assert_empty Dir.glob(File.join(directory, '.slovoklad-*.tmp'))
    end
  end

  def test_temporary_file_is_created_in_destination_directory
    with_directory do |directory|
      path = File.join(directory, 'bibliotheek.json')
      rename_arguments = nil
      original_rename = File.method(:rename)
      File.stub(:rename, lambda { |source, destination|
        rename_arguments = [source, destination]
        original_rename.call(source, destination)
      }) do
        assert_equal true, Library.new([]).save(path)
      end

      refute_nil rename_arguments
      assert_equal File.expand_path(directory), File.dirname(rename_arguments.first)
      assert_equal File.expand_path(path), rename_arguments.last
    end
  end

  def test_failed_rename_preserves_original_and_removes_temporary_file
    with_directory do |directory|
      path = File.join(directory, 'bibliotheek.json')
      original_content = '{"subjects": [{"name": "behouden"}]}'
      File.write(path, original_content)

      File.stub(:rename, ->(_source, _destination) { raise IOError, 'simulated replacement failure' }) do
        result = Library.new([]).save(path)
        assert_instance_of IOError, result
      end

      assert_equal original_content, File.read(path)
      assert_empty Dir.glob(File.join(directory, '.slovoklad-*.tmp'))
    end
  end

  def test_save_and_open_support_unicode_and_spaces_in_paths
    with_directory do |directory|
      path = File.join(directory, 'Mijn bibliotheek – 日本語.json')
      assert_equal true, Library.new([]).save(path)

      loaded = Library.new
      assert_nil loaded.open(path)
      assert_equal 'Subject', loaded.subjects.first.name
    end
  end
end
