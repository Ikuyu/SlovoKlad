# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'

# This test exercises JSON loading only, not ZIP/APKG or SQLite functionality.
$LOADED_FEATURES << 'zip.rb'
$LOADED_FEATURES << 'sqlite3.rb'
require_relative '../models/library'

class LibraryFileSizeTest < Minitest::Test
  def test_open_rejects_oversized_library_before_reading_contents
    Dir.mktmpdir('slovoklad oversized library ') do |directory|
      path = File.join(directory, 'oversized.json')
      File.open(path, 'wb') { |file| file.truncate(Library::MAX_LIBRARY_FILE_SIZE + 1) }

      existing_subject = Subject.new('Existing library')
      library = Library.new([existing_subject])
      existing_subjects = library.subjects
      error = library.open(path)

      assert_instance_of ArgumentError, error
      assert_match(/maximum supported size of 512 MiB/, error.message)
      assert_same existing_subjects, library.subjects
      assert_equal ['Existing library'], library.subjects.map(&:name)
    end
  end
end
