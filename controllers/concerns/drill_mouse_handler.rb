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


  def handle_mouse_verb_table_drill_scroll(x, y, direction)
    return false unless @current_study_mode == :verb_table_drill

    region = @verb_table_drill_mouse_region
    return false unless region &&
                        x >= region[:x] && x < region[:x] + region[:width] &&
                        y >= region[:y] && y < region[:y] + region[:height]

    rows = Array(@verb_table_drill_rows)
    return false if rows.empty?

    current = @verb_table_drill_current_idx.to_i
    target = if direction == :up
               [current - 1, 0].max
             else
               [current + 1, rows.length - 1].min
             end
    move_verb_table_drill_selection(target)
    true
  end

  def handle_mouse_drill_hover(x, y)
    return false unless @current_study_mode == :drill

    region = @drill_mouse_region
    inside = region &&
             x >= region[:x] && x < region[:x] + region[:width] &&
             y >= region[:y] && y < region[:y] + region[:height]
    @drill_mouse_x = inside ? x : nil
    @drill_mouse_y = inside ? y : nil
    true
  end

  def handle_mouse_verb_table_drill_hover(x, y)
    return false unless @current_study_mode == :verb_table_drill

    region = @verb_table_drill_mouse_region
    inside = region &&
             x >= region[:x] && x < region[:x] + region[:width] &&
             y >= region[:y] && y < region[:y] + region[:height]

    @verb_table_drill_mouse_x = inside ? x : nil
    @verb_table_drill_mouse_y = inside ? y : nil
    !!inside
  end

  def handle_mouse_verb_table_drill_click(x, y)
    return false unless @current_study_mode == :verb_table_drill

    region = @verb_table_drill_mouse_region
    return false unless region &&
                        x >= region[:x] && x < region[:x] + region[:width] &&
                        y >= region[:y] && y < region[:y] + region[:height]

    rows = Array(@verb_table_drill_rows)
    index = @verb_table_drill_scroll.to_i + (y - region[:y])
    return true unless index >= 0 && index < rows.length

    column_region = Array(@verb_table_drill_column_regions).find do |column|
      x >= column[:x] && x < column[:x] + column[:width]
    end
    return true unless column_region

    table = @library&.selected_verb_table
    columns = verb_table_drill_columns(table)
    verb = rows[index]
    prompt_key = verb_table_drill_prompt_key(verb, index, AppConfig.settings.study_strategy)
    clicked_key = column_region[:key]
    values = verb_table_drill_values(verb, table, columns)
    return true if clicked_key == :infinitive || clicked_key == prompt_key
    return true if values[clicked_key].to_s.strip.empty?

    move_verb_table_drill_selection(index)
    (@verb_table_drill_cursor_keys ||= {})[index] = clicked_key
    revealed = (@verb_table_drill_revealed ||= {})[index] ||= []
    revealed << clicked_key unless revealed.include?(clicked_key)
    SoundManager.play(:select)
    true
  end

  def handle_mouse_spot_the_differences_hover(x, y)
    return false unless @current_study_mode == :spot_the_differences

    inside = Array(@spot_differences_mouse_regions).any? do |item|
      x >= item[:x] && x < item[:x] + item[:width] &&
        y == item[:y]
    end
    @spot_differences_mouse_x = inside ? x : nil
    @spot_differences_mouse_y = inside ? y : nil
    !!inside
  end

  def handle_mouse_spot_the_differences_click(x, y)
    return false unless @current_study_mode == :spot_the_differences

    target = Array(@spot_differences_mouse_regions).find do |item|
      x >= item[:x] && x < item[:x] + item[:width] &&
        y >= item[:y] && y < item[:y] + item[:height]
    end
    if target
      @spot_differences_cursor_frozen = false
      @spot_differences_active_side = target[:side]
      (@spot_differences_cursor_keys ||= [nil, nil])[target[:side]] = target[:key]
      select_spot_difference_form(target[:side], target[:key])
    end
    true
  end

  def handle_mouse_drill_click(x, y)
    unless @current_study_mode == :drill
      @drill_last_mouse_clicked_index = nil
      return false
    end

    region = @drill_mouse_region
    return false unless region
    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    index = @drill_viewport_start.to_i + (y - region[:y])
    return false unless index >= 0 && index < @cards_to_test.length

    return true if @test_timer_paused == true
    return true if @drill_last_mouse_clicked_index == index

    @drill_last_mouse_clicked_index = index
    @test_current_idx = index
    @test_show_meaning = true
    @drill_mouse_scroll_active = false
    restart_drill_timer if @test_drill_timed == true
    SoundManager.play(:select)
    true
  end
end
