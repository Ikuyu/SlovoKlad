# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'

# This test exercises JSON loading only, not ZIP/APKG or SQLite functionality.
$LOADED_FEATURES << 'zip.rb'
$LOADED_FEATURES << 'sqlite3.rb'
require_relative '../models/library'
require_relative '../config/cli_handler'

class LibraryJsonValidationTest < Minitest::Test
  def with_json_file(contents)
    Dir.mktmpdir('slovoklad json validation ') do |directory|
      path = File.join(directory, 'library.json')
      File.write(path, contents)
      yield path
    end
  end

  def test_open_reports_invalid_json_syntax
    with_json_file('{"subjects": ]') do |path|
      error = Library.new.open(path)

      assert_instance_of JSON::ParserError, error
      assert_match(/unexpected token|unexpected character/i, error.message)
    end
  end

  def test_open_rejects_valid_json_without_library_structure
    with_json_file('{"name":"Not a SlovoKlad library","version":1}') do |path|
      error = Library.new.open(path)

      assert_instance_of ArgumentError, error
      assert_match(/Invalid SlovoKlad library: missing required "subjects" array/, error.message)
    end
  end

  def test_open_rejects_subjects_with_the_wrong_type
    with_json_file('{"subjects":{}}') do |path|
      error = Library.new.open(path)

      assert_instance_of ArgumentError, error
      assert_match(/Invalid SlovoKlad library: "subjects" must be an array/, error.message)
    end
  end
end
