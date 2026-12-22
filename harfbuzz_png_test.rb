#!/usr/bin/env ruby
# frozen_string_literal: true

# Isolated HarfBuzz -> transparent PNG -> Kitty Graphics Protocol experiment.
#
# This does not change SlovoKlad's editor or its rendering pipeline. It tests
# shaped text with caller-supplied theme colors and a transparent background.
#
# Usage:
#   ruby harfbuzz_png_test.rb [OPTIONS] FONT_FILE TEXT [SCRIPT DIRECTION LANGUAGE]
#
# Examples:
#   ruby harfbuzz_png_test.rb --foreground  ffffff --background none \
#     "$HOME/Library/Fonts/NotoSansHebrew[wdth,wght].ttf" \
#     "שָׁלוֹם עֲלֵיכֶם, מַה שְּׁלוֹמְךָ?" hebr rtl he
#
#   ruby harfbuzz_png_test.rb --foreground  202020 --background f4f1e8 \
#     "$HOME/Library/Fonts/NotoSansHebrew[wdth,wght].ttf" "שלום?" hebr rtl he
#
# Colors accept RRGGBB or RRGGBBAA (with or without '#').
# Background 'none' means transparent. Defaults: black foreground, transparent
# background. The standalone test receives colors explicitly; it does not yet
# read SlovoKlad's theme.
#
# Requires hb-view and a terminal with Kitty Graphics Protocol support.

require 'base64'
require 'open3'
require 'optparse'
require 'tempfile'

options = {
  foreground: '000000',
  background: 'none'
}

parser = OptionParser.new do |opts|
  opts.banner = "Usage: ruby #{$PROGRAM_NAME} [OPTIONS] FONT_FILE TEXT [SCRIPT DIRECTION LANGUAGE]"
  opts.on('--foreground COLOR', 'Text color: RRGGBB or RRGGBBAA') do |value|
    options[:foreground] = value
  end
  opts.on('--background COLOR', 'Background: RRGGBB, RRGGBBAA, or none (transparent)') do |value|
    options[:background] = value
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

def normalize_color(value, allow_none: false)
  return 'none' if allow_none && value.downcase == 'none'

  color = value.delete_prefix('#')
  return color if color.match?(/\A(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\z/)

  raise ArgumentError, "Invalid color '#{value}'. Use RRGGBB, RRGGBBAA#{' or none' if allow_none}."
end

begin
  foreground = normalize_color(options[:foreground])
  background = normalize_color(options[:background], allow_none: true)
rescue ArgumentError => e
  warn e.message
  exit 2
end

script ||= 'auto'
direction ||= 'auto'
language ||= 'und'

unless system('hb-view', '--version', out: File::NULL, err: File::NULL)
  warn 'hb-view was not found. Install HarfBuzz command-line tools first.'
  exit 2
end

Tempfile.create(['slovoklad-harfbuzz-', '.png']) do |image|
  image.close

  command = [
    'hb-view',
    "--direction=#{direction}",
    "--script=#{script}",
    "--language=#{language}",
    "--foreground=#{foreground}",
    "--background=#{background}",
    "--output-file=#{image.path}",
    font_file,
    text
  ]

  stdout, stderr, status = Open3.capture3(*command)
  unless status.success? && File.file?(image.path) && File.size?(image.path)
    warn stderr unless stderr.empty?
    warn stdout unless stdout.empty?
    warn 'hb-view could not create the test image.'
    exit 1
  end

  encoded = Base64.strict_encode64(File.binread(image.path))
  chunks = encoded.scan(/.{1,4096}/)

  # Kitty Graphics Protocol: transmit the PNG and display it at the cursor.
  chunks.each_with_index do |chunk, index|
    more = index == chunks.length - 1 ? 0 : 1
    header = index.zero? ? "a=T,t=d,f=100,m=#{more};" : "m=#{more};"
    $stdout.write("\e_G#{header}#{chunk}\e\\")
  end

  $stdout.write("\n")
  $stdout.flush
end
