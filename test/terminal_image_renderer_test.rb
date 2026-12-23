# frozen_string_literal: true

require 'minitest/autorun'
require 'stringio'
require_relative '../lib/terminal_image_renderer'

class TerminalImageRendererTest < Minitest::Test
  def setup
    @output = StringIO.new
    @renderer = TerminalImageRenderer.new(output: @output, supported: true)
    @request = {
      pixels: ([255, 0, 0, 255] * 2).pack('C*'),
      width: 2,
      height: 1,
      x: 4,
      y: 2,
      columns: 2,
      rows: 1
    }
  end

  def test_disabled_backend_does_not_write_terminal_sequences
    output = StringIO.new
    renderer = TerminalImageRenderer.new(output: output, supported: false)

    refute renderer.display_terminal_image(@request)
    refute renderer.clear_terminal_image
    assert_empty output.string
  end

  def test_transmits_rgba_at_requested_cell_position_and_restores_cursor
    assert @renderer.display_terminal_image(@request)

    output = @output.string
    assert_includes output, "\e7"
    assert_includes output, "\e[3;5H"
    assert_includes output, "a=T,f=32,s=2,v=1,i=#{@renderer.image_id},m=0,c=2,r=1,C=1,q=2"
    assert_includes output, "a=T,f=32,s=2,v=1,i=#{@renderer.image_id},m=0,c=2,r=1,C=1,q=2"
    assert_includes output, "\e8"
    assert output.index("\e7") < output.index("a=t")
    assert output.index("a=T") < output.index("\e8")
  end


  def test_allows_terminal_to_derive_rows_from_source_aspect_ratio
    request = @request.reject { |key, _| key == :rows }

    assert @renderer.display_terminal_image(request)
    assert_includes @output.string, "a=T,f=32,s=2,v=1,i=#{@renderer.image_id},m=0,c=2,C=1,q=2"
    refute_includes @output.string, "a=T,f=32,s=2,v=1,i=#{@renderer.image_id},m=0,c=2,r=1,C=1,q=2,c=2,r="
  end

  def test_displays_at_source_pixel_size_without_cell_scaling
    request = @request.reject { |key, _| %i[columns rows].include?(key) }

    assert @renderer.display_terminal_image(request)
    assert_includes @output.string, "a=T,f=32,s=2,v=1,i=#{@renderer.image_id},m=0,C=1,q=2"
  end

  def test_replacing_and_clearing_an_image_deletes_previous_image
    @renderer.display_terminal_image(@request)
    @output.truncate(0)
    @output.rewind

    @renderer.display_terminal_image(@request)
    assert_includes @output.string, "a=T,f=32"
    refute_includes @output.string, "a=d,d=I,i=#{@renderer.image_id}"
    assert_includes @output.string, "a=T,f=32,s=2,v=1,i=#{@renderer.image_id},m=0,c=2,r=1,C=1,q=2"

    @output.truncate(0)
    @output.rewind
    assert @renderer.clear_terminal_image
    assert_includes @output.string, "a=d,d=I,i=#{@renderer.image_id}"
    refute @renderer.clear_terminal_image
  end

  def test_chunks_large_rgba_payloads
    request = @request.merge(
      pixels: ("\xAA".b * (1025 * 4)),
      width: 1025
    )

    @renderer.display_terminal_image(request)

    assert_includes @output.string, "m=1,q=2;"
    assert_includes @output.string, "m=0,q=2;"
  end

  def test_rejects_incomplete_rgba_data
    request = @request.merge(pixels: "\x00".b)

    assert_raises(ArgumentError) do
      @renderer.display_terminal_image(request)
    end
  end

  def test_detects_ghostty_and_explicit_opt_in
    assert TerminalImageRenderer.new(output: StringIO.new, env: { 'TERM_PROGRAM' => 'ghostty' }).supported?
    assert TerminalImageRenderer.new(output: StringIO.new, env: { 'SLOVOKLAD_KITTY_GRAPHICS' => '1' }).supported?
    refute TerminalImageRenderer.new(output: StringIO.new, env: {}).supported?
  end
end
