#!/usr/bin/env ruby
# frozen_string_literal: true

# Experimental HarfBuzz + FreeType renderer.
# Unlike harfbuzz_png_test.rb, this creates RGBA pixels in memory and sends
# them directly through the Kitty Graphics Protocol. No PNG or hb-view is used.
#
# Usage:
#   ruby harfbuzz_freetype_rgba_test.rb [OPTIONS] FONT_FILE TEXT [SCRIPT DIRECTION LANGUAGE]
#
# Requires a C compiler, pkg-config, HarfBuzz, FreeType, and Kitty Graphics support.

require 'base64'
require 'open3'
require 'optparse'
require 'shellwords'
require 'tmpdir'

options = {
  foreground: 'C8D6E8',
  size: 48
}

parser = OptionParser.new do |opts|
  opts.banner = "Usage: ruby #{$PROGRAM_NAME} [OPTIONS] FONT_FILE TEXT [SCRIPT DIRECTION LANGUAGE]"
  opts.on('--foreground COLOR', 'Six-digit RGB foreground color') do |value|
    options[:foreground] = value.delete_prefix('#')
  end
  opts.on('--size PIXELS', Integer, 'Font size in pixels (8..256)') do |value|
    options[:size] = value
  end
  opts.on('-h', '--help', 'Show this help') do
    puts opts
    exit
  end
end

begin
  parser.parse!
rescue OptionParser::ParseError => e
  warn e.message
  warn parser
  exit 2
end

font_file, text, script, direction, language = ARGV
if font_file.nil? || text.nil?
  warn parser
  exit 2
end

unless File.file?(font_file)
  warn "Font file not found: #{font_file}"
  exit 2
end

unless options[:size].between?(8, 256)
  warn 'Font size must be between 8 and 256 pixels.'
  exit 2
end

unless options[:foreground].match?(/\A[0-9a-fA-F]{6}\z/)
  warn 'Foreground must be a six-digit RGB color.'
  exit 2
end

script ||= 'Arab'
direction ||= 'rtl'
language ||= 'ar'

root = File.expand_path(__dir__)
source = File.join(root, 'harfbuzz_freetype_rgba.c')

unless File.file?(source)
  warn "C renderer source not found: #{source}"
  exit 2
end

begin
  cflags, status = Open3.capture2('pkg-config', '--cflags', 'harfbuzz', 'freetype2')
  abort 'pkg-config could not find HarfBuzz and FreeType. Install both libraries and pkg-config first.' unless status.success?

  libs, status = Open3.capture2('pkg-config', '--libs', 'harfbuzz', 'freetype2')
  abort 'pkg-config could not find the HarfBuzz and FreeType linker flags.' unless status.success?

  Dir.mktmpdir('slovoklad-hb-ft-') do |directory|
    executable = File.join(directory, 'harfbuzz_freetype_rgba')

    compile_command = [
      ENV.fetch('CC', 'cc'),
      '-std=c11',
      '-O2',
      *Shellwords.split(cflags),
      source,
      '-o', executable,
      *Shellwords.split(libs),
      '-lm'
    ]

    _compile_output, compile_error, compile_status =
      Open3.capture3(*compile_command)

    unless compile_status.success?
      warn compile_error
      abort 'Could not compile the HarfBuzz + FreeType renderer.'
    end

    render_command = [
      executable,
      font_file,
      text,
      options[:size].to_s,
      script,
      direction,
      language,
      options[:foreground]
    ]

    raw, render_error, render_status =
      Open3.capture3(*render_command, binmode: true)

    unless render_status.success?
      warn render_error
      abort 'The HarfBuzz + FreeType renderer failed.'
    end

    abort 'Renderer returned an incomplete RGBA image.' if raw.bytesize < 8

    width, height = raw.byteslice(0, 8).unpack('L<L<')
    pixels = raw.byteslice(8..)

    unless width.positive? && height.positive? &&
           pixels.bytesize == width * height * 4
      abort 'Renderer returned invalid RGBA dimensions or pixel data.'
    end

    encoded = Base64.strict_encode64(pixels)
    chunks = encoded.scan(/.{1,4096}/)

    chunks.each_with_index do |chunk, index|
      more = index == chunks.length - 1 ? 0 : 1
      header = if index.zero?
                 "a=T,f=32,s=#{width},v=#{height},m=#{more},q=2;"
               else
                 "m=#{more},q=2;"
               end
      $stdout.write("\e_G#{header}#{chunk}\e\\")
    end

    $stdout.write("\n")
    $stdout.flush
  end
rescue Errno::ENOENT => e
  warn "Required command not found: #{e.message}"
  warn 'Install Xcode Command Line Tools, pkg-config, HarfBuzz, and FreeType.'
  exit 2
end
