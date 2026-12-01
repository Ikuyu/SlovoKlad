module PlayMemoryMouseHandler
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
