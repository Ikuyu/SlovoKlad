# frozen_string_literal: true

require 'ratatui_ruby'
require_relative 'lib/ratin_field'

# Exercise the same FriBidi layout used by RatinField#display_value.
# Each test occupies one terminal row so all eight cases remain visible.
TESTS = [
  ['Hebrew niqqud', 'שָׁלוֹם עֲלֵיכֶם, מַה שְּׁלוֹמְךָ?'],
  ['Hebrew punctuation', 'מִי אַתָּה וּמֵאַיִן בָּאתָ?'],
  ['Arabic marks', 'بَتِثُجْ؟'],
  ['Arabic sentence', 'السَّلَامُ عَلَيْكُمْ؟'],
  ['Arabic joining', 'بتثج؟'],
  ['Persian', 'سلام، حال شما چطور است؟'],
  ['Mixed LTR/RTL', 'ABC العربية 123 XYZ؟'],
  ['Mixed Hebrew', 'ABC שָׁלוֹם 123 XYZ?']
].freeze

def visual_line(label, logical_text)
  field = RatinField.new
  field.text = logical_text

  # editor_visual_layout is the app's own FriBidi-to-grapheme mapping.
  # The public visual_text helper must produce the same order on every terminal.
  expected_visual = field.editor_visual_layout.map { |item| item[:char] }.join
  actual_visual = RatinField.visual_text(logical_text)
  unless actual_visual == expected_visual
    raise "Bidi helper mismatch for #{label}: #{actual_visual.inspect} != #{expected_visual.inspect}"
  end

  # Build spans in that exact visual order, just as display_value does.
  spans = [
    RatatuiRuby::Text::Span.new(
      content: "#{label}: ",
      style: {}
    )
  ]

  field.editor_visual_layout.each do |item|
    spans << RatatuiRuby::Text::Span.new(
      content: item[:char],
      style: {}
    )
  end

  RatatuiRuby::Text::Line.new(spans: spans)
end

begin
  print "\e[?25l"
  $stdout.flush

  RatatuiRuby.run do |tui|
    # Match app.rb: SlovoKlad owns bidi ordering, not the terminal.
    print "\e[8l"
    $stdout.flush

    running = true

    while running
      tui.draw do |frame|
        area = frame.area

        TESTS.each_with_index do |(label, logical_text), index|
          next if index >= area.height

          frame.render_widget(
            RatatuiRuby::Widgets::Paragraph.new(
              text: visual_line(label, logical_text)
            ),
            RatatuiRuby::Layout::Rect.new(
              x: area.x,
              y: area.y + index,
              width: area.width,
              height: 1
            )
          )
        end
      end

      event = tui.poll_event(timeout: 0.1)
      next unless event

      event_text = "#{event} #{event.inspect}"
      running = false if event_text.match?(/(?:char|key).*q/i) ||
                         event_text.match?(/Char\(["']?q["']?\)/i)
    end
  end
ensure
  # Restore terminal bidi mode and cursor state, as app.rb does on exit.
  $stdout.write("\e[8h\e[0m\e[?25h")
  $stdout.flush
end
