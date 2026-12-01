module DrillMouseHandler
  def handle_mouse_drill_scroll(x, y, direction)
    return false unless @current_study_mode == :drill

    region = @drill_mouse_region

    return false unless region
    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    total_rows = @test_drill_total_lines.to_i
    return false if total_rows.zero?

    visible_rows = [(@test_drill_visible_rows || 1).to_i, 1].max
    max_offset = [total_rows - visible_rows, 0].max
    current = @test_drill_scroll_y.to_i

    new_offset = if direction == :up
                   [current - 1, 0].max
                 else
                   [current + 1, max_offset].min
                 end

    @test_drill_scroll_y = new_offset
    @drill_mouse_scroll_active = true

    true
  end

  def handle_mouse_drill_click(x, y)
    region = @drill_mouse_region
    return false unless region
    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    index = @drill_viewport_start.to_i + (y - region[:y])
    return false unless index >= 0 && index < @cards_to_test.length

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    previous_click = @last_drill_mouse_click
    if previous_click && previous_click[:index] == index &&
       (now - previous_click[:time]) <= 0.35
      @last_drill_mouse_click = nil
      return true
    end
    @last_drill_mouse_click = { index: index, time: now }

    @test_show_meaning = false if index != @test_current_idx.to_i
    @test_current_idx = index
    @drill_mouse_scroll_active = false

    handle_drill_input('enter', [])
    true
  end
end
