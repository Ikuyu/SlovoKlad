# frozen_string_literal: true

module FontStyleHelper
  private

  # =========================================================================
  # UNIVERSELE TAAL-GEÏSOLEERDE SPAN SPLITTER
  # 👉 F3 switches ASCII and Cyrillic between regular and handwritten styles.
  #    Hebrew and Arabic retain their existing dedicated-font rendering.
  # =========================================================================
  def build_study_handwritten_line(tui, raw_value, base_style, is_handwritten)
    text = raw_value.to_s

    is_ascii_or_cyrillic = lambda do |char|
      char.match?(/\A(?:[\x00-\x7F]|\p{Cyrillic})\z/)
    end

    build_span_style = lambda do |content_str|
      style_copy = base_style.dup
      first_char = content_str.each_char.find { |char| !char.match?(/\p{M}/) } ||
                   content_str.each_char.first
      if is_handwritten && first_char && is_ascii_or_cyrillic.call(first_char)
        style_copy[:modifiers] = Array(style_copy[:modifiers]) | [:italic]
      end
      style_copy
    end

    spans = []
    segment = +''

    text.chars.each do |char|
      if segment.empty?
        segment << char
      elsif is_ascii_or_cyrillic.call(segment[-1]) == is_ascii_or_cyrillic.call(char)
        segment << char
      else
        spans << RatatuiRuby::Text::Span.new(content: segment, style: build_span_style.call(segment))
        segment = +'' << char
      end
    end
    unless segment.empty?
      spans << RatatuiRuby::Text::Span.new(content: segment,
                                           style: build_span_style.call(segment))
    end

    RatatuiRuby::Text::Line.new(spans: spans)
  end
end
