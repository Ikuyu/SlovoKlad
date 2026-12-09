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
  def test_cli_reports_invalid_json_with_parser_details
    with_json_file('{"subjects": ]') do |path|
      _stdout, stderr = capture_io do
        begin
          CliHandler.send(:validate_existing_library_file!, path)
        rescue SystemExit
          # Invalid JSON must stop the CLI before the TUI starts.
        end
      end

      assert_match(/Incorrect JSON:/, stderr)
      refute_match(/The specified file is not valid JSON/, stderr)
    end
  end

  def test_cli_reports_valid_json_with_an_incompatible_library_structure
    with_json_file('{"name":"unrelated"}') do |path|
      _stdout, stderr = capture_io do
        begin
          CliHandler.send(:validate_existing_library_file!, path)
        rescue SystemExit
          # An unrelated JSON document must be rejected before the TUI starts.
        end
      end

      assert_match(/not a valid SlovoKlad library/, stderr)
    end
  end

  def test_cli_rejects_existing_files_without_json_extension
    Dir.mktmpdir('slovoklad non-json file ') do |directory|
      path = File.join(directory, 'library.txt')
      File.write(path, '{"subjects":[]}')

      _stdout, stderr = capture_io do
        begin
          CliHandler.send(:validate_existing_library_file!, path)
        rescue SystemExit
          # A non-JSON extension must be rejected before loading.
        end
      end

      assert_match(/not a JSON file/, stderr)
    end
  end

  def test_cli_reports_empty_json_files_as_incorrect_json
    with_json_file('') do |path|
      _stdout, stderr = capture_io do
        begin
          CliHandler.send(:validate_existing_library_file!, path)
        rescue SystemExit
          # Empty JSON files must receive a clear CLI error.
        end
      end

      assert_match(/Incorrect JSON: empty file \(0 bytes\)\./, stderr)
    end
  end

end
