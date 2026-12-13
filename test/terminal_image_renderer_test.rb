# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/terminal_image_renderer'

class TerminalImageRendererTest < Minitest::Test
  def test_detects_ghostty_and_iterm2_graphics_support
    renderer = TerminalImageRenderer.new
    previous_program = ENV['TERM_PROGRAM']
    previous_iterm = ENV['ITERM_SESSION_ID']
    previous_ghostty = ENV['GHOSTTY_RESOURCES_DIR']

    ENV['TERM_PROGRAM'] = 'ghostty'
    ENV.delete('ITERM_SESSION_ID')
    ENV.delete('GHOSTTY_RESOURCES_DIR')
    assert renderer.graphics_supported?

    ENV['TERM_PROGRAM'] = 'iTerm.app'
    refute ENV.key?('ITERM_SESSION_ID')
    assert renderer.graphics_supported?
  ensure
    previous_program ? ENV['TERM_PROGRAM'] = previous_program : ENV.delete('TERM_PROGRAM')
    previous_iterm ? ENV['ITERM_SESSION_ID'] = previous_iterm : ENV.delete('ITERM_SESSION_ID')
    previous_ghostty ? ENV['GHOSTTY_RESOURCES_DIR'] = previous_ghostty : ENV.delete('GHOSTTY_RESOURCES_DIR')
  end

  def test_builds_terminal_image_request_for_png
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'image.png')
      File.binwrite(path, 'png')
      renderer = TerminalImageRenderer.new
      previous_program = ENV['TERM_PROGRAM']
      ENV['TERM_PROGRAM'] = 'ghostty'
      rect = Struct.new(:x, :y, :width, :height).new(4, 6, 12, 8)

      assert_equal(
        { path: path, x: 4, y: 6, width: 12, height: 8 },
        renderer.terminal_request({ path: path }, rect)
      )
    ensure
      previous_program ? ENV['TERM_PROGRAM'] = previous_program : ENV.delete('TERM_PROGRAM')
    end
  end

  def test_allows_official_wikimedia_image_hosts_over_https
    renderer = TerminalImageRenderer.new

    assert renderer.send(:allowed_image_uri?, URI('https://thumb.wikimedia.org/example.jpg'))
    assert renderer.send(:allowed_image_uri?, URI('https://upload.wikimedia.org/example.jpg'))
  end

  def test_rejects_non_wikimedia_image_hosts_and_non_https_urls
    renderer = TerminalImageRenderer.new

    refute renderer.send(:allowed_image_uri?, URI('https://thumb.wikimedia.org.attacker.example/example.jpg'))
    refute renderer.send(:allowed_image_uri?, URI('https://example.org/example.jpg'))
    refute renderer.send(:allowed_image_uri?, URI('http://thumb.wikimedia.org/example.jpg'))
  end

end
