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

  def test_save_and_open_preserve_verb_tables
    with_directory do |directory|
      path = File.join(directory, 'verb tables.json')
      verb = Verb.new(
        infinitive: 'говорить',
        forms: { aspect: 'imperfective', present: { first_person: 'говорю' } },
        meaning: 'spreken'
      )
      table = VerbTable.new(language: 'ru', name: 'Basiswerkwoorden', verbs: [verb])

      assert_equal true, Library.new([], [table]).save(path)

      loaded = Library.new
      assert_nil loaded.open(path)
      loaded_table = loaded.verb_tables.fetch(0)

      assert_equal table.id, loaded_table.id
      assert_equal table.id, loaded.selected_verb_table_id
      assert_equal loaded_table, loaded.selected_verb_table
      assert_equal 'ru', loaded_table.language
      assert_equal 'говорить', loaded_table.verbs.first.infinitive
      assert_equal 'говорю', loaded_table.verbs.first.forms.fetch('present').fetch('first_person')
      assert_equal 'spreken', loaded_table.verbs.first.meaning
    end
  end

  def test_open_legacy_library_initializes_empty_verb_tables
    with_directory do |directory|
      path = File.join(directory, 'legacy.json')
      File.write(path, '{"subjects": []}')

      loaded = Library.new
      assert_nil loaded.open(path)
      assert_empty loaded.verb_tables
    end
  end
end
