# frozen_string_literal: true

require 'ratatui_ruby'
require 'ffi'

# ============================================================
# FRIBIDI NATIVE INTERFACE
# ============================================================

module FriBidiNative
  extend FFI::Library

  ffi_lib 'fribidi'

  attach_function :fribidi_log2vis,
                  %i[pointer int32 pointer pointer pointer pointer pointer],
                  :int

  attach_function :fribidi_get_bidi_type,
                  [:uint32],
                  :uint32
end

# ============================================================
# FRIBIDI PROCESSING
# ============================================================

module SlovoKladBidi
  module_function

  def rtl_char?(char)
    return false unless char

    cp = char.ord

    (0x0590..0x08FF).cover?(cp) ||
      (0xFB1D..0xFDFF).cover?(cp) ||
      (0xFE70..0xFEFF).cover?(cp)
  end

  # Determine paragraph direction from the first strong character.
  def paragraph_direction(text)
    first_strong = text.to_s.scan(/\X/).lazy.map do |cluster|
      cluster.each_char.find do |char|
        char.match?(/\p{L}/) && !char.match?(/\p{M}/)
      end
    end.find(&:itself)

    first_strong && rtl_char?(first_strong) ? :rtl : :ltr
  end

  # Convert logical Unicode text into visual Unicode text using FriBidi.
  def visual_text(text)
    value = text.to_s
    return value if value.empty?

    # Keep the original grapheme clusters intact.
    clusters = value.scan(/\X/)
    logical_codepoints = value.codepoints
    count = logical_codepoints.length

    input_ptr = FFI::MemoryPointer.new(:uint32, count)
    input_ptr.write_array_of_uint32(logical_codepoints)

    visual_ptr = FFI::MemoryPointer.new(:uint32, count)
    logical_to_visual_ptr = FFI::MemoryPointer.new(:int32, count)
    visual_to_logical_ptr = FFI::MemoryPointer.new(:int32, count)
    levels_ptr = FFI::MemoryPointer.new(:uint8, count)

    base_direction_ptr = FFI::MemoryPointer.new(:uint32)

    base_codepoint =
      paragraph_direction(value) == :rtl ? 0x05D0 : 0x0041

    base_direction_ptr.write_uint32(
      FriBidiNative.fribidi_get_bidi_type(base_codepoint)
    )

    result = FriBidiNative.fribidi_log2vis(
      input_ptr,
      count,
      base_direction_ptr,
      visual_ptr,
      logical_to_visual_ptr,
      visual_to_logical_ptr,
      levels_ptr
    )

    return value if result.zero?

    # Map every logical codepoint to its original grapheme cluster.
    logical_index_to_cluster = Array.new(count)

    logical_index = 0

    clusters.each_with_index do |cluster, cluster_index|
      cluster.codepoints.each do
        logical_index_to_cluster[logical_index] = cluster_index
        logical_index += 1
      end
    end

    # Use FriBidi's visual-to-logical mapping to determine
    # the visual order of grapheme clusters.
    visual_to_logical =
      visual_to_logical_ptr.get_array_of_int32(0, count)

    visual_cluster_order = visual_to_logical.filter_map do |logical_position|
      next if logical_position.negative?

      logical_index_to_cluster[logical_position]
    end.uniq

    # Preserve any clusters not represented in the mapping.
    visual_cluster_order +=
      (0...clusters.length).to_a - visual_cluster_order

    # Reassemble using the ORIGINAL contents of each cluster.
    visual_cluster_order.map { |index| clusters[index] }.join
  end

  # Return FriBidi's actual visual codepoint sequence.
  # This is deliberately separate from visual_text, which reorders
  # complete grapheme clusters and may not preserve Arabic joining context.
  def codepoint_visual_text(text)
    value = text.to_s
    return value if value.empty?

    codepoints = value.codepoints
    count = codepoints.length

    input_ptr = FFI::MemoryPointer.new(:uint32, count)
    input_ptr.write_array_of_uint32(codepoints)
    visual_ptr = FFI::MemoryPointer.new(:uint32, count)
    base_direction_ptr = FFI::MemoryPointer.new(:uint32)

    base_codepoint =
      paragraph_direction(value) == :rtl ? 0x05D0 : 0x0041

    base_direction_ptr.write_uint32(
      FriBidiNative.fribidi_get_bidi_type(base_codepoint)
    )

    result = FriBidiNative.fribidi_log2vis(
      input_ptr,
      count,
      base_direction_ptr,
      visual_ptr,
      nil,
      nil,
      nil
    )

    return value if result.zero?

    visual_ptr.get_array_of_uint32(0, count).pack('U*')
  end
end

# ============================================================
# CONFIGURATION
# ============================================================

# Keep logical Unicode as the default terminal input.
# The terminal may perform bidi and Arabic shaping itself.
TEXT = 'שָׁלוֹם עֲלֵיכֶם, מַה שְּׁלוֹמְךָ?'
ARABIC_TEXT = 'السَّلَامُ عَلَيْكُمْ'
# All four letters are dual-joining; useful for checking Arabic shaping.
ARABIC_JOINING_TEST = 'بتثج'
# Mixed-direction probe: Latin, Arabic, digits, and Latin in one LTR paragraph.
ARABIC_MIXED_TEST = 'ABC العربية 123 XYZ'
# Persian letters, including non-joining and joining letter behavior.
PERSIAN_LETTERS_TEST = 'پچژگ'
# Arabic letters with fatha, kasra, damma, and sukun.
ARABIC_DIACRITICS_TEST = 'بَتِثُجْ'
# A longer Persian RTL sentence with spaces and punctuation.
PERSIAN_SENTENCE_TEST = 'سلام، حال شما چطور است؟'

# ============================================================
# TERMINAL INFORMATION
# ============================================================

puts "RatatuiRuby: #{defined?(RatatuiRuby)}"
puts "Version: #{Gem.loaded_specs['ratatui_ruby']&.version}"
puts "TERM_PROGRAM: #{ENV['TERM_PROGRAM'].inspect}"
puts "TERM_PROGRAM_VERSION: #{ENV['TERM_PROGRAM_VERSION'].inspect}"
puts "TERM: #{ENV['TERM'].inspect}"
puts "TTY: #{$stdout.tty?}"
puts
puts 'Terminal bidi mode: logical Unicode is sent unchanged.'
puts
puts "Logical text: #{TEXT}"
puts "Visual text:  #{SlovoKladBidi.visual_text(TEXT)}"
puts
puts '--- ARABIC DIRECT OUTPUT (NO RATATUI) ---'
puts "Arabic phrase: #{ARABIC_TEXT}"
puts "Joining test:  #{ARABIC_JOINING_TEST}"
puts "Mixed RTL/LTR:  #{ARABIC_MIXED_TEST}"
puts "Persian letters: #{PERSIAN_LETTERS_TEST}"
puts "Arabic marks:    #{ARABIC_DIACRITICS_TEST}"
puts "Persian sentence: #{PERSIAN_SENTENCE_TEST}"
puts
puts 'Press q to quit.'

# ============================================================
# TEXT VARIANTS
# ============================================================

FRIBIDI_TEXT = SlovoKladBidi.visual_text(TEXT)
ARABIC_FRIBIDI_CODEPOINTS = SlovoKladBidi.codepoint_visual_text(ARABIC_TEXT)
MIXED_FRIBIDI_CODEPOINTS = SlovoKladBidi.codepoint_visual_text(ARABIC_MIXED_TEST)

puts "\n--- FRIБIDI CODEPOINT VISUAL OUTPUT ---"
puts "Arabic visual: #{ARABIC_FRIBIDI_CODEPOINTS}"
puts "Mixed visual:  #{MIXED_FRIBIDI_CODEPOINTS}"

puts "\n--- ORIGINAL GRAPHEME CLUSTERS ---"

TEXT.scan(/\X/).each do |cluster|
  puts "#{cluster.inspect}: " +
       cluster.codepoints.map { |cp| 'U+%04X' % cp }.join(' ')
end

puts "\n--- FRIBIDI GRAPHEME CLUSTERS ---"

FRIBIDI_TEXT.scan(/\X/).each do |cluster|
  puts "#{cluster.inspect}: " +
       cluster.codepoints.map { |cp| 'U+%04X' % cp }.join(' ')
end

def show_clusters(label, text)
  puts "\n#{label}"

  text.scan(/\X/).each_with_index do |cluster, index|
    codepoints = cluster.codepoints.map do |cp|
      'U+%04X' % cp
    end

    puts format('%2d: %-12s %s', index, cluster, codepoints.join(' '))
  end
end

show_clusters('ORIGINAL', TEXT)
show_clusters('FRIBIDI', FRIBIDI_TEXT)

puts "\nOriginal codepoints:"
puts TEXT.codepoints.map { |cp| 'U+%04X' % cp }.join(' ')

puts "\nFriBidi codepoints:"
puts FRIBIDI_TEXT.codepoints.map { |cp| 'U+%04X' % cp }.join(' ')

FRIBIDI_CLUSTERS = FRIBIDI_TEXT.scan(/\X/)

# 1. Original logical text (reference only).
widget_logical = RatatuiRuby::Widgets::Paragraph.new(
  text: TEXT
)

# 2. Complete visual text produced by FriBidi.
widget_visual = RatatuiRuby::Widgets::Paragraph.new(
  text: FRIBIDI_TEXT
)

# 3. FriBidi visual output represented as grapheme spans.
spans_visual = FRIBIDI_CLUSTERS.map do |cluster|
  RatatuiRuby::Text::Span.new(content: cluster)
end

widget_visual_spans = RatatuiRuby::Widgets::Paragraph.new(
  text: RatatuiRuby::Text::Line.new(spans: spans_visual)
)

# 4. FriBidi visual output represented as individual codepoint spans.
spans_codepoints = FRIBIDI_TEXT.each_char.map do |char|
  RatatuiRuby::Text::Span.new(content: char)
end

widget_codepoint_spans = RatatuiRuby::Widgets::Paragraph.new(
  text: RatatuiRuby::Text::Line.new(spans: spans_codepoints)
)

widget_arabic = RatatuiRuby::Widgets::Paragraph.new(
  text: ARABIC_TEXT
)

widget_arabic_joining = RatatuiRuby::Widgets::Paragraph.new(
  text: ARABIC_JOINING_TEST
)

widget_arabic_mixed = RatatuiRuby::Widgets::Paragraph.new(
  text: ARABIC_MIXED_TEST
)

widget_persian_letters = RatatuiRuby::Widgets::Paragraph.new(
  text: PERSIAN_LETTERS_TEST
)

widget_arabic_diacritics = RatatuiRuby::Widgets::Paragraph.new(
  text: ARABIC_DIACRITICS_TEST
)

widget_persian_sentence = RatatuiRuby::Widgets::Paragraph.new(
  text: PERSIAN_SENTENCE_TEST
)

widget_arabic_fribidi_codepoints = RatatuiRuby::Widgets::Paragraph.new(
  text: ARABIC_FRIBIDI_CODEPOINTS
)

widget_mixed_fribidi_codepoints = RatatuiRuby::Widgets::Paragraph.new(
  text: MIXED_FRIBIDI_CODEPOINTS
)

# ============================================================
# TERMINAL INITIALIZATION
# ============================================================

begin
  print "\e[?25l"
  $stdout.flush

  RatatuiRuby.run do |tui|
    running = true

    while running
      tui.draw do |frame|
        area = frame.area

        rows = [
          [0, '1. Original logical text (reference)', widget_logical],
          [3, '2. FriBidi visual text', widget_visual],
          [6, '3. FriBidi visual grapheme spans', widget_visual_spans],
          [9, '4. FriBidi visual codepoint spans', widget_codepoint_spans],
          [12, '5. Arabic logical Unicode text', widget_arabic],
          [15, '6. Arabic joining test (logical Unicode, no FriBidi)', widget_arabic_joining],
          [18, '7. Mixed RTL/LTR text (logical Unicode, no FriBidi)', widget_arabic_mixed],
          [21, '8. Persian letters (logical Unicode, no FriBidi)', widget_persian_letters],
          [24, '9. Arabic diacritics (logical Unicode, no FriBidi)', widget_arabic_diacritics],
          [27, '10. Persian sentence (logical Unicode, no FriBidi)', widget_persian_sentence],
          [30, '11. Arabic FriBidi visual codepoints (experimental)', widget_arabic_fribidi_codepoints],
          [33, '12. Mixed FriBidi visual codepoints (experimental)', widget_mixed_fribidi_codepoints]
        ]

        rows.each do |offset, label, widget|
          y = area.y + offset

          next if y >= area.y + area.height

          frame.render_widget(
            RatatuiRuby::Widgets::Paragraph.new(text: label),
            RatatuiRuby::Layout::Rect.new(
              x: area.x,
              y: y,
              width: area.width,
              height: 1
            )
          )

          next if y + 1 >= area.y + area.height

          frame.render_widget(
            widget,
            RatatuiRuby::Layout::Rect.new(
              x: area.x,
              y: y + 1,
              width: area.width,
              height: 1
            )
          )
        end

        info = "Logical clusters: #{TEXT.scan(/\X/).length} | " \
               "Visual clusters: #{FRIBIDI_CLUSTERS.length} | " \
               'Press q to quit'

        info_y = area.y + area.height - 1

        if info_y > area.y
          frame.render_widget(
            RatatuiRuby::Widgets::Paragraph.new(text: info),
            RatatuiRuby::Layout::Rect.new(
              x: area.x,
              y: info_y,
              width: area.width,
              height: 1
            )
          )
        end
      end

      event = tui.poll_event(timeout: 0.1)
      next unless event

      event_text = "#{event} #{event.inspect}"

      if event_text.match?(/(?:char|key).*q/i) ||
         event_text.match?(/Char\(["']?q["']?\)/i)
        running = false
      end
    end
  end
ensure
  sequences = "\e[0m\e[?25h"

  $stdout.write(sequences)
  $stdout.flush
end

puts 'Test completed.'
