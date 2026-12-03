#!/usr/bin/env ruby
# frozen_string_literal: true

# Standalone monochrome layout prototype for the SlovoKlad startup screen.
# Run from the repository root with: ruby dev/startup_screen_prototype.rb
# This intentionally does not load the application or change user settings.

require 'io/console'

PIXEL_FONT = {
  'A' => %w[01110 10001 10001 11111 10001 10001 10001],
  'D' => %w[11110 10001 10001 10001 10001 10001 11110],
  'K' => %w[10001 10010 10100 11000 10100 10010 10001],
  'L' => %w[10000 10000 10000 10000 10000 10000 11111],
  'O' => %w[01110 10001 10001 10001 10001 10001 01110],
  'S' => %w[01111 10000 10000 01110 00001 00001 11110],
  'V' => %w[10001 10001 10001 10001 01010 01010 00100]
}.freeze

WORD = 'SLOVOKLAD'

def pixel_word(word)
  glyphs = word.chars.map { |char| PIXEL_FONT.fetch(char) }
  7.times.map do |row|
    glyphs.map { |glyph| glyph[row] }.join('0')
  end
end

def centered(text, width)
  text.center(width)
end

def draw_bar(width, left:, middle:, right:)
  inner = width - 4
  left_width = (inner * left).round
  middle_width = (inner * middle).round
  right_width = inner - left_width - middle_width
  '  ' + ('█' * left_width) + '  ' + ('█' * middle_width) + '  ' +
    ('█' * right_width) + '  '
end

def render
  width, height = IO.console.winsize
  width = [width, 60].max
  height = [height, 15].max

  # Use a compact 1-cell bitmap font so the complete word fits in a normal
  # terminal. Each bitmap row is vertically doubled for a substantial logo.
  logo = pixel_word(WORD)
  logo_width = logo.first.length
  top = [((height - 13) / 2), 1].max

  lines = Array.new(height) { ' ' * width }
  lines[top] = centered(draw_bar(width, left: 0.23, middle: 0.54, right: 0.23), width)
  lines[top + 1] = centered(' ' * [width - 4, 1].max, width)

  logo.each_with_index do |row, index|
    rendered = row.tr('1', '█').tr('0', ' ')
    lines[top + 2 + (index * 2)] = centered(rendered, width)
    lines[top + 3 + (index * 2)] = centered(rendered, width)
  end

  lines[top + 16] = centered(draw_bar(width, left: 0.23, middle: 0.54, right: 0.23), width) if top + 16 < height
  lines[top + 17] = centered(draw_bar(width, left: 0.33, middle: 0.34, right: 0.33), width) if top + 17 < height

  print "\e[2J\e[H"
  lines.each { |line| puts line[0, width] }
  puts
  puts centered('Monochrome layout prototype  •  Press any key to close', width)
end

begin
  render
  STDIN.getch
ensure
  print "\e[0m\e[2J\e[H"
end
