#!/usr/bin/env ruby
# frozen_string_literal: true

# Isolated HarfBuzz -> PNG -> Kitty Graphics Protocol experiment.
#
# This does not change SlovoKlad's editor or its rendering pipeline. It tests
# whether a shaped raster image can be displayed by the terminal.
#
# Usage:
#   ruby harfbuzz_png_test.rb FONT_FILE TEXT [SCRIPT DIRECTION LANGUAGE]
#
# Example:
#   ruby harfbuzz_png_test.rb \
#     "$HOME/Library/Fonts/NotoSansHebrew[wdth,wght].ttf" \
#     "שָׁלוֹם עֲלֵיכֶם, מַה שְּׁלוֹמְךָ?" hebr rtl he
#
# Requires hb-view and a terminal with Kitty Graphics Protocol support.

require 'base64'
require 'open3'
require 'tempfile'

font_file, text, script, direction, language = ARGV

if font_file.nil? || text.nil?
  warn "Usage: ruby #{$PROGRAM_NAME} FONT_FILE TEXT [SCRIPT DIRECTION LANGUAGE]"
  exit 2
end

unless File.file?(font_file)
  warn "Font file not found: #{font_file}"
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
    header = index.zero? ? "a=T,t=f,f=100,m=#{more};" : "m=#{more};"
    $stdout.write("\e_G#{header}#{chunk}\e\\")
  end

  $stdout.write("\n")
  $stdout.flush
end
