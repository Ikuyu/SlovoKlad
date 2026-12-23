# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/ratin_field'

class ArabicTextShapingTest < Minitest::Test
  def visual_text(text)
    field = RatinField.new(direction: :rtl)
    field.text = text
    field.visual_text
  end

  def test_shapes_connected_arabic_letters_as_unicode_presentation_forms
    logical_text = 'سلام'
    rendered = visual_text(logical_text)
    presentation_forms = rendered.codepoints.count do |codepoint|
      (0xFB50..0xFDFF).cover?(codepoint) ||
        (0xFE70..0xFEFF).cover?(codepoint)
    end

    assert_equal 4, presentation_forms
    assert_equal logical_text.length, rendered.length
  end

  def test_preserves_arabic_combining_marks_and_logical_source_text
    logical_text = 'السَّلَامُ عَلَيْكُمْ؟'
    field = RatinField.new(direction: :rtl)
    field.text = logical_text

    rendered = field.visual_text

    assert_equal logical_text, field.text
    assert_equal logical_text.codepoints.length, rendered.codepoints.length
    assert_equal logical_text.scan(/\p{M}/).length, rendered.scan(/\p{M}/).length
  end

  def test_leaves_non_arabic_text_unchanged
    assert_equal 'SlovoKlad 123', visual_text('SlovoKlad 123')
  end
end
