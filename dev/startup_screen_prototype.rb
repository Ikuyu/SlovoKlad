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

def colored_pixel_word(word, default_color, first_group_color, second_group_color)
  glyphs = word.chars.map do |char|
    PIXEL_FONT.fetch(char).map do |row|
      row.chars.map { |pixel| pixel * HORIZONTAL_SCALE }.join.tr('1', '█').tr('0', ' ')
    end
  end

  glyphs.first.length.times.map do |row|
    glyphs.each_with_index.map do |glyph, index|
      color = if index < 3
                first_group_color || default_color
              elsif index < 6
                second_group_color || default_color
              else
                default_color
              end
      paint(glyph[row], color)
    end.join(' ')
  end
end

def continuous_three_color_bar(width, colors, block: '██')
  total_cells = width / HORIZONTAL_SCALE
  usable_cells = (width - 4) / HORIZONTAL_SCALE
  outer_width = (usable_cells * 0.23).round
  middle_width = usable_cells - (outer_width * 2)
  second = (middle_width * 0.65).round + 1
  remaining = total_cells - second
  first = remaining / 2
  third = remaining - first

  [
    paint(block * first, colors[0]),
    paint(block * second, colors[1]),
    paint(block * third, colors[2])
  ].join
end

def startup_bar(width, accent_color, colors, block: '██')
  # Three separate zones: left block, segmented middle block, right block.
  # The middle block itself uses three colors.
  gap = 2
  usable_cells = (width - (gap * 2)) / HORIZONTAL_SCALE
  outer_width = (usable_cells * 0.23).round
  middle_width = usable_cells - (outer_width * 2)
  middle_left = (middle_width * 0.17).round
  middle_accent = (middle_width * 0.65).round + 1
  middle_right = middle_width - middle_left - middle_accent

  [
    paint(block * outer_width, colors[:outer_left]),
    ' ' * gap,
    paint(block * middle_left, colors[:middle_left]),
    paint(block * middle_accent, accent_color),
    paint(block * middle_right, colors[:right]),
    ' ' * gap,
    paint(block * outer_width, colors[:right])
  ].join
end

theme = active_theme_colors
foreground = theme.fetch(:foreground, AppThemes::THEME_DATA[:default][:foreground])
bar_colors = {
  outer_left: theme.fetch(:window_border, AppThemes::THEME_DATA[:default][:window_border]),
  middle_left: theme.fetch(:table_header_text, AppThemes::THEME_DATA[:default][:table_header_text]),
  right: theme.fetch(:foreground, AppThemes::THEME_DATA[:default][:foreground])
}
lower_bar_colors = bar_colors.merge(outer_left: theme.fetch(:window_border, AppThemes::THEME_DATA[:default][:window_border]))
top_accent = theme.fetch(:window_title, AppThemes::THEME_DATA[:default][:window_title])
first_lower_accent = theme.fetch(:window_shortcut_section, AppThemes::THEME_DATA[:default][:window_shortcut_section])
lower_accent = theme.fetch(:selected_row_background, AppThemes::THEME_DATA[:default][:selected_row_background])

width = ENV.fetch('COLUMNS', '100').to_i
width = 100 if width.zero?
used_theme_keys = %i[
  window_border table_header_text foreground window_title
  window_shortcut_section selected_row_background
  background cursor_text cursor_color selection_background
]
already_used_colors = used_theme_keys.filter_map { |key| theme[key] }.uniq
unused_logo_colors = theme.reject { |key, _value| used_theme_keys.include?(key) }
                           .values.compact.uniq
                           .reject { |color| already_used_colors.include?(color) }
first_logo_color, second_logo_color = unused_logo_colors.first(2)
logo = colored_pixel_word(WORD, foreground, first_logo_color, second_logo_color)
logo_width = pixel_word(WORD).first.length
if logo_width > width
  warn "Terminal width must be at least #{logo_width} columns (current: #{width})."
  exit 1
end

bar_width = (width * LOGO_SCALE).round
bar_width -= bar_width % HORIZONTAL_SCALE
bar_width = [bar_width, logo_width].max
top_bar = startup_bar(bar_width, top_accent, bar_colors)
first_lower_bar = startup_bar(bar_width, first_lower_accent, lower_bar_colors)
lower_three_colors = [
  theme.fetch(:table_header_text, AppThemes::THEME_DATA[:default][:table_header_text]),
  theme.fetch(:selected_row_background, AppThemes::THEME_DATA[:default][:selected_row_background]),
  foreground
]
thin_lower_bar = continuous_three_color_bar(bar_width, lower_three_colors, block: '▁▁')
solid_lower_bar = continuous_three_color_bar(bar_width, lower_three_colors)
lines = []
bar_left = (width - bar_width) / 2
bar_right = width - bar_width - bar_left
center_bar = ->(bar) { (' ' * bar_left) + bar + (' ' * bar_right) }
3.times { lines << center_bar.call(top_bar) }
lines << ''
logo_padding = (width - logo_width) / 2
logo.each do |line|
  lines << (' ' * logo_padding) + line + (' ' * (width - logo_width - logo_padding))
end
lines << ''
lines << center_bar.call(first_lower_bar)
lines << center_bar.call(thin_lower_bar)
lines << center_bar.call(solid_lower_bar)

puts
lines.each { |line| puts line }
puts
