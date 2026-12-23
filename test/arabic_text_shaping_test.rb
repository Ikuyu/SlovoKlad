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

  def test_shapes_arabic_in_mixed_arabic_hebrew_and_latin_text
    logical_text = 'שלום، سلام SlovoKlad 123؟'
    field = RatinField.new(direction: :rtl)
    field.text = logical_text

    rendered = field.visual_text
    presentation_forms = rendered.codepoints.count do |codepoint|
      (0xFB50..0xFDFF).cover?(codepoint) ||
        (0xFE70..0xFEFF).cover?(codepoint)
    end

    assert_operator presentation_forms, :>, 0
    assert_equal logical_text.codepoints.length, rendered.codepoints.length
    assert_equal logical_text, field.text
    hebrew_letters = rendered.codepoints.count { |codepoint| (0x05D0..0x05EA).cover?(codepoint) }
    assert_equal 4, hebrew_letters
    assert_includes rendered, 'SlovoKlad'
    assert_includes rendered, '123'
  end

  def test_shapes_persian_letters_without_changing_logical_text_length
    logical_text = 'می‌روم؟'
    field = RatinField.new(direction: :rtl)
    field.text = logical_text

    rendered = field.visual_text
    presentation_forms = rendered.codepoints.count do |codepoint|
      (0xFB50..0xFDFF).cover?(codepoint) ||
        (0xFE70..0xFEFF).cover?(codepoint)
    end

    assert_operator presentation_forms, :>, 0
    assert_equal logical_text.codepoints.length, rendered.codepoints.length
    assert_equal logical_text, field.text
  end

  def test_visual_caret_stops_do_not_split_arabic_or_hebrew_graphemes
    logical_text = 'السَّلَامُ שלום SlovoKlad'
    field = RatinField.new(direction: :rtl)
    field.text = logical_text

    logical_grapheme_boundaries = [0]
    offset = 0
    logical_text.scan(/\X/).each do |grapheme|
      offset += grapheme.length
      logical_grapheme_boundaries << offset
    end

    visual_boundaries = field.visual_caret_boundaries

    refute_empty visual_boundaries
    assert_includes visual_boundaries, 0
    assert_includes visual_boundaries, logical_text.length
    visual_boundaries.each do |boundary|
      assert_includes logical_grapheme_boundaries, boundary,
                      "caret stop #{boundary} splits a grapheme cluster"
    end
  end

  def test_undo_restores_cursor_before_deleted_arabic_diacritic_after_prior_undo
    field = RatinField.new(direction: :rtl)
    field.text = 'سَلَام'
    field.is_focused = true

    # Create an earlier history entry, then undo it. The next edit happens
    # at a different cursor position while the same text remains on the stack.
    field.handle_key('backspace')
    field.handle_key('z', ['ctrl'])
    assert_equal 'سَلَام', field.text

    field.cursor_index = 2
    field.handle_key('backspace')
    assert_equal 'سلَام', field.text

    field.handle_key('z', ['ctrl'])

    assert_equal 'سَلَام', field.text
    assert_equal 2, field.cursor_index
  end

  def test_visual_shaping_does_not_change_logical_cursor_or_selection_indices
    field = RatinField.new(direction: :rtl)
    field.text = 'السَّلَامُ שלום؟'
    field.cursor_index = 7
    field.selection_start = 2

    expected_cursor = field.cursor_index
    expected_selection = field.selection_start
    field.visual_text

    assert_equal expected_cursor, field.cursor_index
    assert_equal expected_selection, field.selection_start
  end
end
