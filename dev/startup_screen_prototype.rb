#!/usr/bin/env ruby
# frozen_string_literal: true

# Standalone monochrome startup-screen layout preview.
# Run from the repository root: ruby dev/startup_screen_prototype.rb
# No application settings or files are changed.

PIXEL_FONT = {
  'A' => %w[0110 1001 1111 1001 1001],
  'D' => %w[1110 1001 1001 1001 1110],
  'K' => %w[1001 1010 1100 1010 1001],
  'L' => %w[1000 1000 1000 1000 1111],
  'O' => %w[0110 1001 1001 1001 0110],
  'S' => %w[0111 1000 0110 0001 1110],
  'V' => %w[1001 1001 1001 0110 0110]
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

  # Compact five-row letters, retaining the bold double-width pixels.
  glyphs.first.length.times.map { |row| glyphs.map { |glyph| glyph[row] }.join(' ') }
end

def bar_line(width, ratios)
  pixel_gap = 2
  usable_pixels = (width - (pixel_gap * 2)) / HORIZONTAL_SCALE
  first = (usable_pixels * ratios[0]).round
  second = (usable_pixels * ratios[1]).round
  third = usable_pixels - first - second

  ('██' * first) + (' ' * pixel_gap) +
    ('██' * second) + (' ' * pixel_gap) + ('██' * third)
end

width = ENV.fetch('COLUMNS', '100').to_i
width = 100 if width.zero?
logo = pixel_word(WORD).map { |row| row.tr('1', '█').tr('0', ' ') }
logo_width = logo.first.length
if logo_width > width
  warn "Terminal width must be at least #{logo_width} columns (current: #{width})."
  exit 1
end

bar_width = (width * LOGO_SCALE).round
bar_width -= bar_width % HORIZONTAL_SCALE
bar_width = [bar_width, logo_width].max
segmented_bar = bar_line(bar_width, [0.23, 0.54, 0.23])
thin_solid_bar = '▁▁' * (bar_width / HORIZONTAL_SCALE)
solid_bar = '██' * (bar_width / HORIZONTAL_SCALE)
lines = []
2.times { lines << segmented_bar.center(width) }
lines << ''
logo.each { |line| lines << line.center(width) }
lines << ''
lines << segmented_bar.center(width)
lines << thin_solid_bar.center(width)
lines << solid_bar.center(width)

puts
lines.each { |line| puts line }
puts
