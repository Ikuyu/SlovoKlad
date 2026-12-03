#!/usr/bin/env ruby
# frozen_string_literal: true

# Standalone monochrome startup-screen layout preview.
# Run from the repository root: ruby dev/startup_screen_prototype.rb
# No application settings or files are changed.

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
HORIZONTAL_SCALE = 2
LOGO_SCALE = 0.72

def pixel_word(word)
  glyphs = word.chars.map do |char|
    PIXEL_FONT.fetch(char).map do |row|
      row.chars.map { |pixel| pixel * HORIZONTAL_SCALE }.join
    end
  end

  # Keep the bold double-width strokes, but tighten the gaps between letters.
  7.times.map { |row| glyphs.map { |glyph| glyph[row].rstrip }.join(' ') }
end

def bar_line(width, ratios)
  gap = 2
  usable = width - (gap * 2)
  first = (usable * ratios[0]).round
  second = (usable * ratios[1]).round
  third = usable - first - second
  ('█' * first) + (' ' * gap) + ('█' * second) + (' ' * gap) + ('█' * third)
end

width = ENV.fetch('COLUMNS', '100').to_i
width = 100 if width.zero?
logo = pixel_word(WORD).map { |row| row.tr('1', '█').tr('0', ' ') }
logo_width = logo.first.length
if logo_width > width
  warn "Terminal width must be at least #{logo_width} columns (current: #{width})."
  exit 1
end

# The previous bold version was designed around 120 columns. Use a narrower
# canvas and proportionally shorter bars for a more compact overall mark.
bar_width = (width * LOGO_SCALE).round
bar_width = [bar_width, logo_width].max
lines = []
lines << bar_line(bar_width, [0.23, 0.54, 0.23]).center(width)
lines << ''
logo.each { |line| lines << line.center(width) }
lines << ''
lines << bar_line(bar_width, [0.23, 0.54, 0.23]).center(width)
lines << bar_line(bar_width, [0.33, 0.34, 0.33]).center(width)

puts
lines.each { |line| puts line }
puts
