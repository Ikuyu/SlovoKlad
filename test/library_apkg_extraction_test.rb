# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'stringio'

# APKG extraction tests do not need the native ZIP or SQLite extensions.
$LOADED_FEATURES << 'zip.rb'
$LOADED_FEATURES << 'sqlite3.rb'
require_relative '../models/library'

class LibraryApkgExtractionTest < Minitest::Test
  FakeEntry = Struct.new(:size, :contents) do
    def get_input_stream
      StringIO.new(contents)
    end
  end

  def test_streams_database_to_destination
    Dir.mktmpdir('slovoklad-apkg-') do |directory|
      destination = File.join(directory, 'collection.anki2')
      entry = FakeEntry.new(6, 'sqlite')

      bytes_written = Library.new.extract_apkg_database(entry, destination, 16)

      assert_equal 6, bytes_written
      assert_equal 'sqlite', File.binread(destination)
    end
  end

  def test_rejects_declared_size_over_limit_before_opening_stream
    Dir.mktmpdir('slovoklad-apkg-') do |directory|
      destination = File.join(directory, 'collection.anki2')
      entry = FakeEntry.new(17, 'not read')

      error = assert_raises(RuntimeError) do
        Library.new.extract_apkg_database(entry, destination, 16)
      end

      assert_match(/import limit/, error.message)
      refute File.exist?(destination)
    end
  end

  def test_enforces_actual_stream_size_and_removes_partial_file
    Dir.mktmpdir('slovoklad-apkg-') do |directory|
      destination = File.join(directory, 'collection.anki2')
      entry = FakeEntry.new(1, 'this is too large')

      error = assert_raises(RuntimeError) do
        Library.new.extract_apkg_database(entry, destination, 4)
      end

      assert_match(/import limit/, error.message)
      refute File.exist?(destination)
    end
  end
end
