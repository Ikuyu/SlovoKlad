# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'

require_relative '../controllers/concerns/statusbar_handler'

class StatusbarLineCountTest < Minitest::Test
  include StatusbarInputHandler

  def test_counts_newlines_across_chunk_boundaries
    Dir.mktmpdir('slovoklad-line-count-') do |directory|
      path = File.join(directory, 'saved-library.json')
      content = ('a' * (StatusbarInputHandler::FILE_LINE_COUNT_CHUNK_SIZE - 1)) + "\n" + "b\n"
      File.binwrite(path, content)

      assert_equal 2, send(:count_newlines_in_file, path)
    end
  end

  def test_returns_zero_for_a_missing_or_empty_path
    assert_equal 0, send(:count_newlines_in_file, nil)
    assert_equal 0, send(:count_newlines_in_file, '')
  end

  def test_returns_zero_when_file_cannot_be_read
    Dir.mktmpdir('slovoklad-line-count-') do |directory|
      path = File.join(directory, 'missing.json')

      assert_equal 0, send(:count_newlines_in_file, path)
    end
  end
end
