# frozen_string_literal: true

# Standalone end-to-end smoke test for HarfBuzz/FreeType -> Kitty graphics.
# Run from the repository root:
#   ruby test/terminal_image_renderer_smoke_test.rb
#
# Set SLOVOKLAD_ARABIC_FONT to override automatic font discovery.

require_relative '../lib/harfbuzz_freetype_renderer'
require_relative '../lib/terminal_image_renderer'

FONT_CANDIDATES = [
  ENV['SLOVOKLAD_ARABIC_FONT'],
  File.expand_path('~/Library/Fonts/BloxwapMonoArabic-Regular.ttf'),
  File.expand_path('~/.local/share/fonts/BloxwapMonoArabic-Regular.ttf'),
  File.expand_path('~/.fonts/BloxwapMonoArabic-Regular.ttf'),
  '/usr/local/share/fonts/BloxwapMonoArabic-Regular.ttf',
  '/usr/share/fonts/truetype/BloxwapMonoArabic-Regular.ttf'
].compact.freeze

font_path = FONT_CANDIDATES.find { |path| File.file?(path) }
unless font_path
  warn 'BloxwapMonoArabic-Regular.ttf not found.'
  warn 'Set SLOVOKLAD_ARABIC_FONT to its full path and run the test again.'
  exit 1
end

terminal = TerminalImageRenderer.new
unless terminal.supported?
  warn 'Kitty graphics was not detected in this terminal.'
  warn 'For this manual test, retry with SLOVOKLAD_KITTY_GRAPHICS=1.'
  exit 1
end

native = nil
begin
  native = HarfBuzzFreeTypeRenderer.new(font_path: font_path, pixel_size: 36)
  text = 'السَّلَامُ عَلَيْكُمْ؟'
  image = native.render(
    text,
    script: 'Arab',
    direction: 'rtl',
    language: 'ar',
    foreground: [235, 235, 235]
  )

  # Approximate terminal cell dimensions for placement. Kitty scales the
  # raster image to this cell rectangle; the source remains full-resolution.
  columns = [(image.width.to_f / 8).ceil, 1].max
  rows = [(image.height.to_f / 16).ceil, 1].max

  puts "Font: #{font_path}"
  puts "Rendered #{image.width}x#{image.height}px; #{image.glyphs.length} glyphs."
  puts 'The anchor will be at row 3, column 3; the image directly below it.'
  $stdout.flush

  # Print all diagnostics before moving the cursor. Keep the anchor and image
  # placement independent of stderr/stdout buffering and shell output.
  $stdout.write("\e[3;3H\e[2KKitty image anchor")
  $stdout.flush
  puts 'Showing Arabic image below the anchor for 8 seconds...'
  $stdout.flush

  # Hide Ghostty's blinking text cursor while the raster image is visible;
  # it can otherwise appear over the Arabic question mark at the image edge.
  $stdout.write("\e[?25l")
  $stdout.flush

  terminal.display_terminal_image(
    pixels: image.pixels,
    width: image.width,
    height: image.height,
    x: 2,
    y: 3,
    columns: columns,
    rows: rows
  )

  sleep 8
ensure
  terminal.close
  $stdout.write("\e[?25h")
  $stdout.flush
  native&.close
end

warn 'Finished: the RGBA image was sent and the terminal image was cleared.'
