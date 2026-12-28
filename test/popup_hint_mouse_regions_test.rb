# frozen_string_literal: true

require 'minitest/autorun'
require 'unicode/display_width'

require_relative '../views/popup'

class PopupHintMouseRegionsTest < Minitest::Test
  def test_centered_enter_and_escape_hints_use_their_visible_column_positions
    popup = {}
    hint = 'Press <Enter> to confirm or <Esc> to cancel'
    region = { x: 10, y: 20, width: 60, height: 1 }

    PopupView.set_popup_mouse_hint_key_regions(popup, hint, region)

    line_x = region[:x] + (region[:width] - Unicode::DisplayWidth.of(hint)) / 2
    enter_start = hint.index('<Enter>')
    escape_start = hint.index('<Esc>')

    assert_equal(
      [
        {
          key: :enter,
          x: line_x + Unicode::DisplayWidth.of(hint[0...enter_start]) + 1,
          y: region[:y],
          width: Unicode::DisplayWidth.of('Enter'),
          height: 1
        },
        {
          key: :escape,
          x: line_x + Unicode::DisplayWidth.of(hint[0...escape_start]) + 1,
          y: region[:y],
          width: Unicode::DisplayWidth.of('Esc'),
          height: 1
        }
      ],
      popup[:mouse_hint_key_regions]
    )
  end

  def test_left_aligned_hint_regions_start_at_the_token_column
    popup = {}
    hint = 'Press <Enter> to continue'
    region = { x: 7, y: 4, width: 40, height: 1 }

    PopupView.set_popup_mouse_hint_key_regions(popup, hint, region, alignment: :left)

    token_start = hint.index('<Enter>')
    assert_equal 7 + Unicode::DisplayWidth.of(hint[0...token_start]) + 1,
                 popup[:mouse_hint_key_regions].first[:x]
  end
end
