# frozen_string_literal: true

# Ruby/Fiddle adapter for the persistent HarfBuzz + FreeType renderer.
#
# The native library is compiled once per adapter instance when no prebuilt
# library path is supplied. The resulting shared library and native renderer
# stay alive until #close is called.
#
# This adapter deliberately does not integrate with Ratatui or the app loop.

require 'fiddle'
require 'fiddle/import'
require 'fileutils'
require 'open3'
require 'rbconfig'
require 'shellwords'
require 'tmpdir'

class HarfBuzzFreeTypeRenderer
  class Error < StandardError; end

  Glyph = Struct.new(
    :glyph_id, :cluster, :x_advance, :y_advance, :x_offset, :y_offset,
    :x, :y, :bitmap_left, :bitmap_top, :bitmap_width, :bitmap_rows,
    keyword_init: true
  )

  Result = Struct.new(:width, :height, :pixels, :glyphs, keyword_init: true)

  class Native
    include Fiddle::Importer

    def initialize(library_path)
      dlload library_path

      extern 'void* sk_renderer_create(char*, unsigned int, char*, size_t)'
      extern 'int sk_renderer_render(void*, char*, size_t, char*, char*, char*, unsigned int, unsigned char, unsigned char, unsigned char, void*, char*, size_t)'
      extern 'void sk_renderer_destroy(void*)'
      extern 'void sk_render_result_destroy(void*)'
      extern 'unsigned int sk_render_result_width(void*)'
      extern 'unsigned int sk_render_result_height(void*)'
      extern 'void* sk_render_result_pixels(void*)'
      extern 'size_t sk_render_result_pixel_bytes(void*)'
      extern 'size_t sk_render_result_glyph_count(void*)'
      extern 'void* sk_render_result_glyphs(void*)'
    end
  end

  ERROR_BUFFER_SIZE = 512
  GLYPH_INFO_SIZE = 48
  UINT32_SIZE = 4
  INT32_SIZE = 4

  attr_reader :font_path, :pixel_size

  def initialize(font_path:, pixel_size: 48, library_path: nil, compiler: nil)
    @font_path = File.expand_path(font_path)
    @pixel_size = Integer(pixel_size)
    raise ArgumentError, 'Font file not found' unless File.file?(@font_path)
    validate_pixel_size!(@pixel_size)

    @temporary_directory = nil
    path = library_path ? File.expand_path(library_path) : build_library(compiler)
    raise Error, "Native library not found: #{path}" unless File.file?(path)

    @native = Native.new(path)
    error = Fiddle::Pointer.malloc(ERROR_BUFFER_SIZE)
    error[0, ERROR_BUFFER_SIZE] = "\0" * ERROR_BUFFER_SIZE
    @renderer = @native.sk_renderer_create(@font_path, @pixel_size, error, ERROR_BUFFER_SIZE)
    raise Error, native_error(error) if null_pointer?(@renderer)
  rescue StandardError
    close
    raise
  end

  def render(text, script:, direction:, language:, pixel_size: @pixel_size,
             foreground: [200, 214, 232])
    ensure_open!
    text = String(text).encode(Encoding::UTF_8)
    raise ArgumentError, 'Text must not be empty' if text.empty?

    size = Integer(pixel_size)
    validate_pixel_size!(size)
    rgb = normalize_foreground(foreground)

    result_out = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP)
    result_out[0, Fiddle::SIZEOF_VOIDP] = "\0" * Fiddle::SIZEOF_VOIDP
    error = Fiddle::Pointer.malloc(ERROR_BUFFER_SIZE)
    error[0, ERROR_BUFFER_SIZE] = "\0" * ERROR_BUFFER_SIZE

    success = @native.sk_renderer_render(
      @renderer, text, text.bytesize, String(script), String(direction),
      String(language), size, *rgb, result_out, error, ERROR_BUFFER_SIZE
    )
    raise Error, native_error(error) unless success == 1

    result_pointer = Fiddle::Pointer.new(
      result_out[0, Fiddle::SIZEOF_VOIDP].unpack1(pointer_unpack_format)
    )
    raise Error, 'Native renderer returned a null result' if null_pointer?(result_pointer)

    begin
      width = @native.sk_render_result_width(result_pointer)
      height = @native.sk_render_result_height(result_pointer)
      byte_count = @native.sk_render_result_pixel_bytes(result_pointer)
      pixel_pointer = @native.sk_render_result_pixels(result_pointer)
      expected_bytes = width * height * 4
      unless width.positive? && height.positive? && byte_count == expected_bytes &&
             !null_pointer?(pixel_pointer)
        raise Error, 'Native renderer returned invalid RGBA dimensions or data'
      end

      pixels = pointer_view(pixel_pointer)[0, byte_count].dup.force_encoding(Encoding::BINARY)
      glyphs = read_glyphs(result_pointer)

      Result.new(width: width, height: height, pixels: pixels, glyphs: glyphs)
    ensure
      @native.sk_render_result_destroy(result_pointer)
    end
  end

  def close
    if @renderer && @native
      @native.sk_renderer_destroy(@renderer)
      @renderer = nil
    end
    if @temporary_directory
      FileUtils.remove_entry(@temporary_directory) if File.directory?(@temporary_directory)
      @temporary_directory = nil
    end
    nil
  end

  private

  def build_library(compiler)
    root = File.expand_path('../..', __dir__)
    source = File.join(root, 'harfbuzz_freetype_renderer.c')
    header = File.join(root, 'harfbuzz_freetype_renderer.h')
    raise Error, "Native source not found: #{source}" unless File.file?(source) && File.file?(header)

    pkg_config = ENV.fetch('PKG_CONFIG', 'pkg-config')
    cflags, status = Open3.capture2(pkg_config, '--cflags', 'harfbuzz', 'freetype2')
    raise Error, 'pkg-config could not find HarfBuzz and FreeType' unless status.success?
    libs, status = Open3.capture2(pkg_config, '--libs', 'harfbuzz', 'freetype2')
    raise Error, 'pkg-config could not find HarfBuzz and FreeType linker flags' unless status.success?

    @temporary_directory = Dir.mktmpdir('slovoklad-hb-ft-lib-')
    library_name = RbConfig::CONFIG['host_os'].match?(/darwin/i) ? 'libslovoklad_hbft.dylib' : 'libslovoklad_hbft.so'
    output = File.join(@temporary_directory, library_name)
    cc = compiler || ENV.fetch('CC', RbConfig::CONFIG['CC'] || 'cc')
    shared_flags = RbConfig::CONFIG['host_os'].match?(/darwin/i) ? ['-dynamiclib'] : ['-shared', '-fPIC']
    command = [
      *Shellwords.split(cc), '-std=c11', '-O2', *shared_flags,
      *Shellwords.split(cflags), source, '-o', output,
      *Shellwords.split(libs), '-lm'
    ]
    _stdout, stderr, compile_status = Open3.capture3(*command)
    raise Error, "Could not compile native renderer:\n#{stderr}" unless compile_status.success?

    output
  rescue Errno::ENOENT => e
    raise Error, "Required build command not found: #{e.message}"
  end

  def read_glyphs(result_pointer)
    count = @native.sk_render_result_glyph_count(result_pointer)
    pointer = @native.sk_render_result_glyphs(result_pointer)
    raise Error, 'Native renderer returned invalid glyph metadata' if count.positive? && null_pointer?(pointer)

    base = pointer_view(pointer)
    Array.new(count) do |index|
      bytes = base[index * GLYPH_INFO_SIZE, GLYPH_INFO_SIZE]
      values = bytes.unpack('L< L< l< l< l< l< l< l< l< l< L< L<')
      Glyph.new(
        glyph_id: values[0], cluster: values[1],
        x_advance: values[2], y_advance: values[3],
        x_offset: values[4], y_offset: values[5],
        x: values[6], y: values[7],
        bitmap_left: values[8], bitmap_top: values[9],
        bitmap_width: values[10], bitmap_rows: values[11]
      )
    end
  end

  def normalize_foreground(value)
    rgb = if value.is_a?(String)
            hex = value.delete_prefix('#')
            raise ArgumentError, 'Foreground must be six-digit RGB' unless hex.match?(/\A[0-9a-fA-F]{6}\z/)
            [hex[0, 2], hex[2, 2], hex[4, 2]].map { |part| part.to_i(16) }
          else
            Array(value).map { |component| Integer(component) }
          end
    raise ArgumentError, 'Foreground must contain three bytes' unless rgb.length == 3 && rgb.all? { |n| n.between?(0, 255) }
    rgb
  end

  def validate_pixel_size!(size)
    raise ArgumentError, 'Pixel size must be between 8 and 256' unless size.between?(8, 256)
  end

  def native_error(pointer)
    pointer[0, ERROR_BUFFER_SIZE].split("\\0", 2).first.to_s.then { |message| message.empty? ? 'Native renderer failed' : message }
  end

  def pointer_unpack_format
    Fiddle::SIZEOF_VOIDP == 8 ? 'Q<' : 'L<'
  end

  def pointer_view(pointer)
    pointer.is_a?(Fiddle::Pointer) ? pointer : Fiddle::Pointer.new(pointer.to_i)
  end

  def null_pointer?(pointer)
    pointer.nil? || pointer.to_i.zero?
  end

  def ensure_open!
    raise Error, 'Renderer is closed' if @renderer.nil?
  end
end
