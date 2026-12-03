#!/usr/bin/env ruby
# frozen_string_literal: true

# Standalone startup-screen layout preview using the active SlovoKlad theme.
# Run from the repository root: ruby dev/startup_screen_prototype.rb
# Reads existing settings and theme files; does not change them.

require 'yaml'
require 'rbconfig'
require_relative '../config/themes'
require_relative '../config/terminal_theme_resolver'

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
ANSI_RESET = "\e[0m"

def settings_path(app_name)
  file_name = 'settings.yml'
  if Gem.win_platform?
    File.join(ENV['APPDATA'] || File.join(Dir.home, 'AppData', 'Roaming'), app_name, file_name)
  elsif RbConfig::CONFIG['host_os'] =~ /mac|darwin/i
    File.join(Dir.home, 'Library', 'Application Support', app_name, file_name)
  else
    File.join(ENV['XDG_CONFIG_HOME'] || File.join(Dir.home, '.config'), app_name, file_name)
  end
end

def active_theme_colors
  app_info = YAML.safe_load(File.read('app_info.yml'), permitted_classes: [], aliases: false) || {}
  app_name = app_info.fetch('app_name')
  settings_file = settings_path(app_name)
  saved = if File.file?(settings_file)
            YAML.safe_load(File.read(settings_file), permitted_classes: [Symbol], aliases: true, symbolize_names: true) || {}
          else
            {}
          end
  theme_name = (saved[:theme] || :terminal).to_s.sub(/\A:/, '').to_sym
  fallback = AppThemes::THEME_DATA.fetch(:default)

  if AppThemes::THEME_DATA.key?(theme_name)
    if theme_name == :terminal
      resolver = TerminalThemeResolver.new
      resolver.load_colors
      colors = resolver.resolve(AppThemes::THEME_DATA[:terminal], fallback)
      resolver.apply_terminal_contrast(colors)
    else
      AppThemes::THEME_DATA.fetch(theme_name)
    end
  else
    custom_path = saved[:custom_theme_path].to_s
    if !custom_path.empty? && File.file?(custom_path)
      custom = eval("(\n#{File.read(custom_path)}\n)", nil, custom_path) # rubocop:disable Security/Eval
      custom.is_a?(Hash) ? fallback.merge(custom.transform_keys(&:to_sym)) : fallback
    else
      fallback
    end
  end
rescue StandardError => e
  warn "Could not load active theme (#{e.message}); using the default theme."
  AppThemes::THEME_DATA.fetch(:default)
end

def ansi_foreground(color)
  value = color.to_s
  if value.match?(/\A#(?:[0-9a-f]{6}|[0-9a-f]{3})\z/i)
    hex = value.delete_prefix('#')
    hex = hex.chars.map { |char| char * 2 }.join if hex.length == 3
    rgb = hex.scan(/../).map { |channel| channel.to_i(16) }
    "\e[38;2;#{rgb.join(';')}m"
  elsif color.is_a?(Integer)
    "\e[38;5;#{color}m"
  else
    ''
  end
end

def paint(text, color)
  "#{ansi_foreground(color)}#{text}#{ANSI_RESET}"
end

def pixel_word(word)
  glyphs = word.chars.map do |char|
    PIXEL_FONT.fetch(char).map do |row|
      row.chars.map { |pixel| pixel * HORIZONTAL_SCALE }.join
    end
  end

  glyphs.first.length.times.map { |row| glyphs.map { |glyph| glyph[row] }.join(' ') }
end

def colored_bar(width, ratios, block, colors, gaps: false)
  pixel_gap = gaps ? 2 : 0
  usable_pixels = (width - (pixel_gap * 2)) / HORIZONTAL_SCALE
  first = (usable_pixels * ratios[0]).round
  second = (usable_pixels * ratios[1]).round
  third = usable_pixels - first - second
  lengths = [first, second, third]

  parts = lengths.each_with_index.map do |length, index|
    paint(block * length, colors[index])
  end
  gaps ? [parts[0], ' ' * pixel_gap, parts[1], ' ' * pixel_gap, parts[2]].join : parts.join
end

theme = active_theme_colors
foreground = theme.fetch(:foreground, AppThemes::THEME_DATA[:default][:foreground])
bar_colors = %i[window_border window_title window_shortcut_section].map do |key|
  theme.fetch(key, AppThemes::THEME_DATA[:default].fetch(key))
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
ratios = [0.23, 0.54, 0.23]
segmented_bar = colored_bar(bar_width, ratios, '██', bar_colors, gaps: true)
thin_solid_bar = colored_bar(bar_width, ratios, '▁▁', bar_colors)
solid_bar = colored_bar(bar_width, ratios, '██', bar_colors)
lines = []
bar_left = (width - bar_width) / 2\nbar_right = width - bar_width - bar_left\ncenter_bar = ->(bar) { (' ' * bar_left) + bar + (' ' * bar_right) }\n2.times { lines << center_bar.call(segmented_bar) }
lines << ''
logo.each { |line| lines << paint(line.center(width), foreground) }
lines << ''
lines << center_bar.call(segmented_bar)
lines << center_bar.call(thin_solid_bar)
lines << center_bar.call(solid_bar)

puts
lines.each { |line| puts line }
puts
