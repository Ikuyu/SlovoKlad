# frozen_string_literal: true

require 'minitest/autorun'
require 'cgi'
require 'tmpdir'
require_relative '../controllers/concerns/statusbar_handler'

module AppConfig
  FakeSettings = Struct.new(:unused) do
    def language_string(_key)
      'Print'
    end
  end

  def self.settings
    @settings ||= FakeSettings.new
  end
end

class PrintTempfileTest < Minitest::Test
  Card = Struct.new(:term, :context, :meaning)

  class HandlerHarness
    include StatusbarInputHandler

    def cleanup
      @print_tempfile.close! if @print_tempfile
    end

    def generated_path(cards)
      send(:generate_print_file, cards, 'Subject', 'Source', 'Deck')
    end
  end

  def setup
    @handler = HandlerHarness.new
  end

  def teardown
    @handler.cleanup
  end

  def test_print_file_uses_a_unique_private_temporary_file
    path = @handler.generated_path([Card.new('term', nil, 'meaning')])

    assert File.file?(path)
    assert_match(/slovoklad-print-/, File.basename(path))
    refute_equal File.join(Dir.tmpdir, 'flashcards_print.html'), path

    mode = File.stat(path).mode & 0o777
    assert_equal 0o600, mode unless Gem.win_platform?
  end

  def test_print_file_escapes_card_content_as_html
    path = @handler.generated_path([Card.new('<script>alert(1)</script>', 'A & B', '<b>meaning</b>')])
    html = File.read(path)

    refute_includes html, '<script>alert(1)</script>'
    assert_includes html, '&lt;script&gt;alert(1)&lt;/script&gt;'
    assert_includes html, 'A &amp; B'
    assert_includes html, '&lt;b&gt;meaning&lt;/b&gt;'
  end

  def test_generating_a_new_print_file_removes_the_previous_one
    first_path = @handler.generated_path([Card.new('first', nil, 'meaning')])
    second_path = @handler.generated_path([Card.new('second', nil, 'meaning')])

    refute_equal first_path, second_path
    refute File.exist?(first_path)
    assert File.file?(second_path)
  end
end
