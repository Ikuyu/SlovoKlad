module PlayMemoryMouseHandler
  def handle_mouse_play_memory_hover(x, y)
    return false unless @current_study_mode == :memory

    region = @memory_mouse_region
    inside = region &&
             x >= region[:x] && x < region[:x] + region[:width] &&
             y >= region[:y] && y < region[:y] + region[:height]

    @memory_hover_idx = nil
    return false unless inside
    return true if @test_timer_paused == true

    card_width = 4
    card_height = 3
    spacing_x = 1
    cards_per_row = [@memory_cards_per_row.to_i, 1].max

    relative_x = x - (region[:x] + 1)
    relative_y = y - (region[:y] - 2)
    column = relative_x / (card_width + spacing_x)
    row = relative_y / card_height

    return true if relative_x.negative? ||
                   relative_x % (card_width + spacing_x) >= card_width ||
                   column >= cards_per_row

    card_index = (row + @memory_scroll_offset.to_i) * cards_per_row + column
    card = @memory_cards&.[](card_index)
    if card && !card[:matched] && !card[:flipped]
      @memory_hover_idx = card_index
    end

    true
  end

  def handle_mouse_play_memory_scroll(x, y, direction)
    return false unless @active_focus == :study_focus_mode &&
                        @current_study_mode == :memory

    region = @memory_mouse_region
    return false unless region

    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    total_rows = @memory_total_rows.to_i
    return false if total_rows.zero?

    current = @memory_scroll_offset.to_i
    max_offset = @memory_max_scroll.to_i

    @memory_scroll_offset = if direction == :up
                              [current - 1, 0].max
                            else
                              [current + 1, max_offset].min
                            end

    @memory_mouse_scroll_active = true

    true
  end
end
