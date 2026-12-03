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

def expand_vertical_strokes(glyph)
  rows = glyph.map(&:chars)
  vertical_columns = rows.first.each_index.select do |column|
    rows.each_cons(2).any? do |upper, lower|
      upper[column] == '1' && lower[column] == '1'
    end
  end

  rows.map do |row|
    row.each_with_index.map do |pixel, column|
      pixel * (vertical_columns.include?(column) ? 2 : 1)
    end.join
  end
end

def pixel_word(word)
  glyphs = word.chars.map { |char| expand_vertical_strokes(PIXEL_FONT.fetch(char)) }

  7.times.map do |row|
    glyphs.map { |glyph| glyph[row] }.join(' ')
  end
end

def bar_line(width, ratios)
  gap = 2
  usable = width - (gap * 2)
  first = (usable * ratios[0]).round
  second = (usable * ratios[1]).round
  third = usable - first - second
  ('█' * first) + (' ' * gap) + ('█' * second) + (' ' * gap) + ('█' * third)
end

width = ENV.fetch('COLUMNS', '80').to_i
width = 80 if width.zero?
logo = pixel_word(WORD).map { |row| row.tr('1', '█').tr('0', ' ') }
logo_width = logo.first.length
if logo_width > width
  warn "Terminal width must be at least #{logo_width} columns (current: #{width})."
  exit 1
end

lines = []
lines << bar_line(width, [0.23, 0.54, 0.23]).center(width)
lines << ''
logo.each { |row| lines << row.center(width) }
lines << ''
lines << bar_line(width, [0.23, 0.54, 0.23]).center(width)
lines << bar_line(width, [0.33, 0.34, 0.33]).center(width)

puts
lines.each { |line| puts line }
puts
