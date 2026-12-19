# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require 'minitest/mock'

# The export tests do not exercise ZIP or SQLite functionality.
$LOADED_FEATURES << 'zip.rb'
$LOADED_FEATURES << 'sqlite3.rb'
require_relative '../models/library'

class LibraryExportPathTest < Minitest::Test
  def build_library
    card = Card.new('term', nil, 'meaning')
    deck = Deck.new('deck', [card])
    source = Source.new('source', [deck])
    Library.new([Subject.new('subject', [source])])
  end

  def test_custom_archive_name_cannot_escape_the_working_directory_or_follow_a_symlink
    Dir.mktmpdir('slovoklad export ') do |parent|
      working_directory = File.join(parent, 'work')
      FileUtils.mkdir_p(working_directory)
      outside_archive = File.join(parent, 'outside.tar.gz')
      File.write(outside_archive, 'keep this file')

      command = nil
      temporary_archive_path = nil
      staging_mode = nil
      result = Dir.chdir(working_directory) do
        File.symlink(outside_archive, 'outside.tar.gz') unless Gem.win_platform?
        library = build_library
        library.stub(:system, lambda { |*arguments|
          command = arguments
          temporary_archive_path = arguments[2]
          staging_mode = File.stat(arguments[4]).mode & 0o777
          File.write(temporary_archive_path, 'archive contents')
          true
        }) do
          library.execute_tar_bulk_export('csv', false, '../outside')
        end
      end

      assert_equal 'outside.tar.gz', result[:archive_path]
      assert_equal 'keep this file', File.read(outside_archive)
      assert_equal 'tar', command.first
      assert_equal ['-czf', temporary_archive_path, '-C', command[4], '.'], command[1..]
      assert_equal File.expand_path('outside.tar.gz', working_directory), result[:archive_path].then { |path| File.expand_path(path, working_directory) }
      assert File.file?(File.join(working_directory, 'outside.tar.gz'))
      refute File.symlink?(File.join(working_directory, 'outside.tar.gz')) unless Gem.win_platform?
      assert_equal 0o700, staging_mode unless Gem.win_platform?
    end
  end

  def test_default_archive_name_uses_source_library_basename
    Dir.mktmpdir('slovoklad export ') do |directory|
      result = Dir.chdir(directory) do
        library = build_library
        library.stub(:system, lambda { |*arguments|
          File.write(arguments[2], 'archive contents')
          true
        }) do
          library.execute_tar_bulk_export(
            'xml',
            false,
            '',
            source_filename: '/path/to/languages.json'
          )
        end
      end

      assert_match(/\\Alanguages_xml_export_\\d{8}_\\d{6}\\.tar\\.gz\\z/, result[:archive_path])
    end
  end

  def test_failed_tar_command_returns_an_error
    Dir.mktmpdir('slovoklad export ') do |directory|
      result = Dir.chdir(directory) do
        library = build_library
        library.stub(:system, false) do
          library.execute_tar_bulk_export('csv', false, 'export')
        end
      end

      assert_instance_of StandardError, result
      assert_equal 'Failed to create the export archive.', result.message
    end
  end
end
