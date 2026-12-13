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

  def test_reads_bottom_up_24_bit_bmp_into_top_down_rgb_pixels
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'sample.bmp')
      write_bmp(path, width: 1, height: 2, rows: [
        [[255, 0, 0]],
        [[0, 0, 255]]
      ])

      pixels = TerminalImageRenderer.new.send(:read_bmp, path)

      assert_equal [[[255, 0, 0]], [[0, 0, 255]]], pixels
    end
  end

  def test_reads_top_down_24_bit_bmp
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'top-down.bmp')
      write_bmp(path, width: 1, height: -2, rows: [
        [[0, 255, 0]],
        [[0, 0, 255]]
      ])

      pixels = TerminalImageRenderer.new.send(:read_bmp, path)

      assert_equal [[[0, 255, 0]], [[0, 0, 255]]], pixels
    end
  end


  def test_reads_32_bit_bmp_with_standard_bitfield_masks
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'bitfields.bmp')
      pixels = [30, 20, 10, 255].pack('C4')
      masks = [0x00FF0000, 0x0000FF00, 0x000000FF].pack('V3')
      info_header = [40, 1, 1, 1, 32, 3, pixels.bytesize,
                     2835, 2835, 0, 0].pack('V3v2V6')
      offset = 14 + info_header.bytesize + masks.bytesize
      file_size = offset + pixels.bytesize
      file_header = 'BM' + [file_size, 0, 0, offset].pack('VvvV')
      File.binwrite(path, file_header + info_header + masks + pixels)

      decoded = TerminalImageRenderer.new.send(:read_bmp, path)

      assert_equal [[[10, 20, 30]]], decoded
    end
  end

  private

  def write_bmp(path, width:, height:, rows:)
    absolute_height = height.abs
    stride = ((width * 3 + 3) / 4) * 4
    image_data = rows.map do |row|
      packed = row.map { |red, green, blue| [blue, green, red].pack('C3') }.join
      packed + ("\0" * (stride - packed.bytesize))
    end
    image_data = image_data.reverse unless height.negative?
    image_data = image_data.join

    info_header = [
      40, width, height, 1, 24, 0, image_data.bytesize,
      2835, 2835, 0, 0
    ].pack('V3v2V6')
    file_size = 14 + info_header.bytesize + image_data.bytesize
    file_header = 'BM' + [file_size, 0, 0, 54].pack('VvvV')

    File.binwrite(path, file_header + info_header + image_data)
  end
end
