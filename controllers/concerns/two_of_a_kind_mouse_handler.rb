module TwoOfAKindMouseHandler
  def handle_mouse_two_of_a_kind_hover(x, y)
    return false unless @active_focus == :study_focus_mode &&
                        @current_study_mode == :two_of_a_kind

    region = @two_of_a_kind_mouse_region
    inside = region &&
             x >= region[:x] && x < region[:x] + region[:width] &&
             y >= region[:y] && y < region[:y] + region[:height]

    @two_of_a_kind_mouse_x = inside ? x : nil
    @two_of_a_kind_mouse_y = inside ? y : nil
    !!inside
  end

  def handle_mouse_two_of_a_kind_click(x, y)
    return false unless @active_focus == :study_focus_mode &&
                        @current_study_mode == :two_of_a_kind
    return false if @two_of_a_kind_active_player == :computer &&
                    !@two_of_a_kind_waiting_for_answer

    region = @two_of_a_kind_mouse_region
    return false unless region
    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    card_index = @two_of_a_kind_scroll_y.to_i + (y - region[:y])
    return false unless card_index >= 0 && card_index < @user_hand.length

    @user_card_index = card_index
    @two_of_a_kind_mouse_scroll_active = false
    update_two_of_a_kind_header_and_context
    handle_two_of_a_kind_input('enter')
    true
  end

  def handle_mouse_two_of_a_kind_middle_click(x, y)
    return false unless @active_focus == :study_focus_mode &&
                        @current_study_mode == :two_of_a_kind

    region = @two_of_a_kind_mouse_region
    return false unless region
    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    handle_two_of_a_kind_input('tab')
    true
  end

  def handle_mouse_two_of_a_kind_scroll(x, y, direction)
    return false unless @active_focus == :study_focus_mode &&
                        @current_study_mode == :two_of_a_kind

    region = @two_of_a_kind_mouse_region

    return false unless region
    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    total_rows = @user_hand.length
    return false if total_rows.zero?

    visible_rows = [(@two_of_a_kind_visible_rows || 1).to_i, 1].max
    max_offset = [total_rows - visible_rows, 0].max
    current = @two_of_a_kind_scroll_y.to_i

    new_offset = if direction == :up
                   [current - 1, 0].max
                 else
                   [current + 1, max_offset].min
                 end

    @two_of_a_kind_scroll_y = new_offset
    @two_of_a_kind_mouse_scroll_active = true

    true
  end
end
