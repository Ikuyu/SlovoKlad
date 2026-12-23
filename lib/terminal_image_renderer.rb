# frozen_string_literal: true

require 'base64'

# Minimal Kitty Graphics Protocol output for already-rasterized RGBA images.
#
# This backend is deliberately independent of Ratatui and the editor. Callers
# provide pixel dimensions and the intended terminal-cell placement explicitly.
# It is enabled automatically only in terminals with a known Kitty-graphics
# environment marker, or explicitly with SLOVOKLAD_KITTY_GRAPHICS=1.
class TerminalImageRenderer
  CHUNK_SIZE = 4096
  attr_reader :supported, :image_id

  def initialize(output: $stdout, env: ENV, supported: nil)
    @output = output
    @supported = supported.nil? ? detect_support(env) : !!supported
    @image_id = ((Process.pid << 12) ^ object_id) & 0xFFFF_FFFF
    @image_id = 1 if @image_id.zero?
    @displayed = false
    @transmitted = false
    @source_pixels = nil
    @source_dimensions = nil
    @placement_id = 1
  end

  def supported?
    @supported
  end

  # Request keys:
  #   :pixels   binary RGBA String
  #   :width    source image width in pixels
  #   :height   source image height in pixels
  #   :x, :y    zero-based terminal-cell position
  #   :columns, :rows  intended terminal-cell image size
  def display_terminal_image(request)
    return false unless supported?

    image = normalize_request(request)
    source_dimensions = [image[:width], image[:height]]
    source_changed = @transmitted &&
                     (@source_dimensions != source_dimensions || @source_pixels != image[:pixels])
    delete_current_image if source_changed

    @output.write("\e7")
    begin
      @output.write("\e[#{image[:y] + 1};#{image[:x] + 1}H")
      transmit_image(image) unless @transmitted
      place_image(image)
      @output.flush
      @displayed = true
    ensure
      @output.write("\e8")
      @output.flush
    end

    @source_dimensions = source_dimensions
    @source_pixels = image[:pixels].dup

    true
  end

  def clear_terminal_image
    return false unless supported? && @displayed

    delete_current_image
    @transmitted = false
    @source_pixels = nil
    @source_dimensions = nil
    @output.flush
    true
  end

  def close
    clear_terminal_image
  end

  private

  def detect_support(env)
    return true if env['SLOVOKLAD_KITTY_GRAPHICS'] == '1'

    term_program = env['TERM_PROGRAM'].to_s.downcase
    env['TERM'].to_s == 'xterm-kitty' ||
      !env['KITTY_WINDOW_ID'].to_s.empty? ||
      !env['GHOSTTY_RESOURCES_DIR'].to_s.empty? ||
      term_program == 'ghostty' ||
      term_program == 'wezterm'
  end

  def normalize_request(request)
    raise ArgumentError, 'Image request must be a Hash' unless request.is_a?(Hash)

    pixels = request.fetch(:pixels)
    width = Integer(request.fetch(:width))
    height = Integer(request.fetch(:height))
    x = Integer(request.fetch(:x, 0))
    y = Integer(request.fetch(:y, 0))
    columns = request[:columns].nil? ? nil : Integer(request[:columns])
    rows = request[:rows].nil? ? nil : Integer(request[:rows])

    unless pixels.is_a?(String) && pixels.bytesize == width * height * 4
      raise ArgumentError, 'RGBA pixel data must contain exactly width * height * 4 bytes'
    end
    unless width.positive? && height.positive? && (columns.nil? || columns.positive?) &&
           (rows.nil? || rows.positive?)
      raise ArgumentError, 'Image pixel dimensions and optional cell dimensions must be positive'
    end
    raise ArgumentError, 'Image position cannot be negative' if x.negative? || y.negative?

    {
      pixels: pixels.b,
      width: width,
      height: height,
      x: x,
      y: y,
      columns: columns,
      rows: rows
    }
  rescue KeyError, TypeError, ArgumentError => e
    raise e if e.message.start_with?('RGBA', 'Image')

    raise ArgumentError, "Invalid terminal image request: #{e.message}"
  end

  def transmit_image(image)
    encoded = Base64.strict_encode64(image[:pixels])
    chunks = encoded.scan(/.{1,#{CHUNK_SIZE}}/)

    chunks.each_with_index do |chunk, index|
      more = index == chunks.length - 1 ? 0 : 1
      header = if index.zero?
                 "a=t,f=32,s=#{image[:width]},v=#{image[:height]},i=#{@image_id},m=#{more},q=2;"
               else
                 "m=#{more},q=2;"
               end
      @output.write("\e_G#{header}#{chunk}\e\\")
    end
    @transmitted = true
  end

  def place_image(image)
    # A stable placement ID lets the terminal replace the previous location
    # without deleting or retransmitting the source pixels.
    placement = ["a=p", "i=#{@image_id}", "p=#{@placement_id}"]
    placement << "c=#{image[:columns]}" if image[:columns]
    placement << "r=#{image[:rows]}" if image[:rows]
    placement.concat(['C=1', 'q=2'])
    @output.write("\e_G#{placement.join(',')};\e\\")
  end

  def delete_current_image
    @output.write("\e_Ga=d,d=I,i=#{@image_id},q=2;\e\\")
    @displayed = false
    @transmitted = false
  end
end
