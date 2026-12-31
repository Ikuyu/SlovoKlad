# frozen_string_literal: true

module VerbTableDrillInputHandler
  private

  def start_verb_table_drill(settings)
    table = @library&.selected_verb_table
    unless table
      trigger_statusbar_message(settings.language_string(:verb_drill_no_table), type: :info)
      return true
    end

    verbs = active_cards_for_table
    # Match the deck-table study flow: only rows explicitly marked for study
    # (the Study checkbox / card.study flag) are eligible. Cursor or multi-row
    # selection alone must never start a drill.
    rows = Array(verbs).select { |verb| verb.respond_to?(:study) && verb.study == true }
    if rows.empty?
      trigger_statusbar_message(settings.language_string(:verb_drill_select_rows), type: :info)
      return true
    end
    if rows.empty?
      trigger_statusbar_message(settings.language_string(:verb_drill_select_rows), type: :info)
      return true
    end

    @verb_table_drill_rows = rows
    @verb_table_drill_current_idx = 0
    @verb_table_drill_scroll = 0
    @verb_table_drill_revealed = {}
    @verb_table_drill_cursor_keys = {}
    # Initialize the session with the same immediate-start lifecycle as the
    # regular Drill (no quiz countdown or difficulty-selection phase).
    @test_awaiting_difficulty = false
    @test_starting = false
    @test_finished_waiting = false
    @test_time_was_up_notified = false
    @test_progressbar_total = rows.length
    @cards_to_test = rows
    @test_drill_elapsed = 0.0
    @test_drill_timed = false
    @test_drill_timer_max = 2
    @test_time_left = 0
    @test_timer_paused = false
    @test_last_tick_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @current_study_mode = :verb_table_drill
    @active_focus = :study_focus_mode
    @last_focus = :study_focus_mode
    @cockpit_panel_anchor = :table
    @selected_table_rows = []
    true
  end

  def start_spot_the_differences(settings)
    table = @library&.selected_verb_table
    unless table
      trigger_statusbar_message(settings.language_string(:verb_drill_no_table), type: :info)
      return true
    end

    columns = verb_table_drill_columns(table)
    conjugation_columns = columns.reject { |column| %w[infinitive meaning].include?(column[:key].to_s) }
    if conjugation_columns.length < 2
      trigger_statusbar_message(settings.language_string(:spot_differences_need_two_columns), type: :info)
      return true
    end

    selected_verbs = Array(table.verbs).select do |verb|
      verb.respond_to?(:study) && verb.study == true
    end
    remaining = selected_verbs.shuffle
    pairs = []

    until remaining.length < 2
      left_verb = remaining.shift
      partner_index = remaining.index do |candidate|
        !spot_difference_shared_form_keys(left_verb, candidate, conjugation_columns, table).empty?
      end
      next unless partner_index

      right_verb = remaining.delete_at(partner_index)
      shared_keys = spot_difference_shared_form_keys(left_verb, right_verb, conjugation_columns, table)
      # Swap two forms across different conjugation columns. This keeps
      # every original form exactly once while placing the two differences
      # on separate rows whenever the verbs share at least two columns.
      left_key = shared_keys.sample
      right_key = (shared_keys - [left_key]).sample || left_key
      left_values = verb_table_drill_values(left_verb, table, conjugation_columns)
      right_values = verb_table_drill_values(right_verb, table, conjugation_columns)

      pairs << [
        spot_difference_side(left_verb, left_key, right_values[right_key]),
        spot_difference_side(right_verb, right_key, left_values[left_key])
      ]
    end

    if pairs.empty?
      trigger_statusbar_message(settings.language_string(:spot_differences_need_two_verbs), type: :info)
      return true
    end

    @spot_differences_pairs = pairs
    @spot_differences_current_idx = 0
    @spot_differences_selected = [nil, nil]
    @spot_differences_first_choice_side = nil
    @spot_differences_second_choice_marker = false
    @spot_differences_wrong_selections = nil
    @spot_differences_answer_result = nil
    @spot_differences_cursor_keys = pairs.first.map do |side|
      keys = spot_difference_available_form_keys(side[:verb], table)
      keys.find { |key| key != side[:wrong_key] } || side[:wrong_key]
    end
    @spot_differences_cursor_frozen = false
    @spot_differences_active_side = 0
    @spot_differences_form_keys = conjugation_columns.map { |column| column[:key] }
    @spot_differences_mouse_regions = []
    @test_awaiting_difficulty = true
    @test_starting = false
    @test_finished_waiting = false
    @test_time_was_up_notified = false
    @test_progressbar_total = pairs.length
    @cards_to_test = pairs.flatten.map { |side| side[:verb] }
    @test_drill_elapsed = 0.0
    @test_drill_timed = false
    @test_time_left = 0
    @test_timer_paused = false
    @test_last_tick_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @current_study_mode = :spot_the_differences
    @active_focus = :study_focus_mode
    @last_focus = :study_focus_mode
    @cockpit_panel_anchor = :table
    @selected_table_rows = []

    # Show the same difficulty choices in the status bar as Quiz and
    # Multiple Choice while the introductory test screen is displayed.
    trigger_statusbar_message(
      "#{settings.language_string(:statusbar_difficulty)}: #{settings.language_string(:statusbar_levels)}.",
      type: :warning,
      beep: false,
      expires: false
    )
    true
  end

  # A pair is usable only when both verbs have different, populated values
  # in at least one matching conjugation column.
  def spot_difference_shared_form_keys(left_verb, right_verb, columns, table)
    left_values = verb_table_drill_values(left_verb, table, columns)
    right_values = verb_table_drill_values(right_verb, table, columns)
    columns.filter_map do |column|
      key = column[:key]
      left_value = left_values[key].to_s.strip
      right_value = right_values[key].to_s.strip
      key if !left_value.empty? && !right_value.empty? && left_value != right_value
    end
  end

  def spot_difference_available_form_keys(verb, table)
    columns = verb_table_drill_columns(table).reject do |column|
      %w[infinitive meaning].include?(column[:key].to_s)
    end
    values = verb_table_drill_values(verb, table, columns)
    columns.filter_map do |column|
      key = column[:key]
      key unless values[key].to_s.strip.empty?
    end
  end

  def spot_difference_side(verb, wrong_key, wrong_value)
    { verb: verb, wrong_key: wrong_key, wrong_value: wrong_value }
  end

  def handle_spot_the_differences_input(key, modifiers = [])
    return true if @test_finished_waiting == true

    pairs = Array(@spot_differences_pairs)
    return true if pairs.empty?

    raw = key.to_s.sub(/\A:/, '')
    normalized = raw.downcase
    modifier_names = Array(modifiers).map { |modifier| modifier.to_s.downcase }
    ctrl_pressed = modifier_names.any? { |modifier| %w[ctrl control].include?(modifier) }
    shift_pressed = modifier_names.include?('shift') || raw == 'G'
    normalized = { 'b' => 'left', 'f' => 'right' }[normalized] if ctrl_pressed

    # Keyboard navigation takes precedence over the last mouse position.
    # A subsequent mouse-move event will establish hover again.
    if %w[left right up down h j k l home end g].include?(normalized)
      @spot_differences_mouse_x = nil
      @spot_differences_mouse_y = nil
      @spot_differences_cursor_frozen = false
      @spot_differences_second_choice_marker = false
    end

    pair = pairs[@spot_differences_current_idx.to_i]
    return true unless pair

    @spot_differences_selected ||= [nil, nil]
    @spot_differences_cursor_keys ||= [nil, nil]

    case normalized
    when 'f5'
      SoundManager.play(:toggle)
      test_toggle_pause if respond_to?(:test_toggle_pause)
    when 'f2'
      side_index = (@spot_differences_active_side || 0).to_i
      current_verb = pair[side_index]&.[](:verb)
      table = @library&.selected_verb_table
      active_verbs = active_cards_for_table
      table_row = active_verbs&.index { |verb| verb.equal?(current_verb) }
      if table && !table_row.nil? && respond_to?(:handle_table_edit_verb, true)
        handle_table_edit_verb({
          verb_table: table,
          selected_row: table_row,
          return_to_spot_the_differences: true
        })
        @active_focus = :study_focus_mode
        @last_focus = :study_focus_mode
      end
    when 'tab'
      allow_snapshot! if respond_to?(:allow_snapshot!)
      save_history_snapshot if respond_to?(:save_history_snapshot)
      pair.each { |side| side[:verb].study = false }
      @spot_differences_answer_result = nil
      @library_dirty = true
      @table_changed = true
      advance_spot_the_differences_pair(sound: :exclude)
    when 'left', 'h', 'right', 'l'
      next_side = %w[left h].include?(normalized) ? 0 : 1
      if next_side != @spot_differences_active_side
        @spot_differences_answer_result = nil
        @spot_differences_wrong_selections = nil
      end
      @spot_differences_active_side = next_side
    when 'up', 'k', 'down', 'j', 'home', 'end', 'g'
      side_index = (@spot_differences_active_side || 0).to_i
      keys = spot_difference_available_form_keys(pair[side_index][:verb], @library&.selected_verb_table)
      current_key = @spot_differences_cursor_keys[side_index]
      target = case normalized
               when 'home' then 0
               when 'end' then keys.length - 1
               when 'g' then shift_pressed ? keys.length - 1 : 0
               else
                 direction = %w[up k].include?(normalized) ? -1 : 1
                 current = current_key ? (keys.index(current_key) || 0) : (direction.negative? ? keys.length : -1)
                 [[current + direction, 0].max, keys.length - 1].min
               end
      target_key = keys[target]
      # Keep the confirmed choice dimmed with its cursor until the cursor
      # actually moves. A navigation key that leaves it on the same row
      # does not release the stored choice.
      if target_key && target_key != current_key
        @spot_differences_answer_result = nil
        @spot_differences_wrong_selections = nil
        if @spot_differences_selected[side_index]
          @spot_differences_selected[side_index] = nil
          @spot_differences_first_choice_side = nil if @spot_differences_first_choice_side == side_index
        end
      end
      @spot_differences_cursor_keys[side_index] = target_key if target_key
    when 'enter', 'return', "\r", "\n", 'space', ' '
      side_index = (@spot_differences_active_side || 0).to_i
      key_to_select = @spot_differences_cursor_keys[side_index]
      select_spot_difference_form(side_index, key_to_select)
    when '='
      handle_table_speech({ cards_list: pair.map { |side| side[:verb] }, selected_row: 0 })
    else
      true
    end
    true
  end

  def select_spot_difference_form(side_index, form_key)
    pair = Array(@spot_differences_pairs)[@spot_differences_current_idx.to_i]
    return unless pair && [0, 1].include?(side_index) && form_key

    @spot_differences_selected ||= [nil, nil]
    @spot_differences_cursor_keys ||= [nil, nil]
    # Remember the exact row chosen on this side. This also covers mouse
    # selections, so returning to this side restores the cursor to that row.
    @spot_differences_cursor_keys[side_index] = form_key
    # Selecting a new answer dismisses any result label left from the previous pair.
    @spot_differences_answer_result = nil
    # A new attempt clears the visual feedback from the previous one.
    @spot_differences_wrong_selections = nil
    @spot_differences_first_choice_side = side_index if @spot_differences_selected.none?
    @spot_differences_selected[side_index] = form_key
    @spot_differences_second_choice_marker = false

    if @spot_differences_selected.all?
      @spot_differences_second_choice_marker = true
      correct = pair.each_with_index.all? do |side, index|
        @spot_differences_selected[index] == side[:wrong_key]
      end
      SoundManager.play(correct ? :right : :wrong)

      if correct
        @spot_differences_answer_result = :right
        advance_spot_the_differences_pair
      else
        # Keep the two incorrect choices visibly crossed out for the next
        # attempt instead of interrupting the exercise with a status message.
        @spot_differences_answer_result = :wrong
        @spot_differences_wrong_selections = @spot_differences_selected.dup
        @spot_differences_cursor_keys = @spot_differences_selected.dup
        @spot_differences_active_side = side_index
        @spot_differences_selected = [nil, nil]
        @spot_differences_cursor_frozen = true
      end
    else
      SoundManager.play(:select)
      @spot_differences_active_side = 1 - side_index
    end
  end

  def advance_spot_the_differences_pair(sound: :select)
    @table_changed = true
    @spot_differences_current_idx = @spot_differences_current_idx.to_i + 1
    if @spot_differences_current_idx >= Array(@spot_differences_pairs).length
      SoundManager.play(:finished, force: true)
      @test_finished_waiting = true
      return
    end

    pair = @spot_differences_pairs[@spot_differences_current_idx]
    @spot_differences_selected = [nil, nil]
    @spot_differences_first_choice_side = nil
    @spot_differences_second_choice_marker = false
    @spot_differences_wrong_selections = nil
    @spot_differences_active_side = 0
    @spot_differences_cursor_keys = pair.map do |side|
      keys = spot_difference_available_form_keys(side[:verb], @library&.selected_verb_table)
      keys.find { |key| key != side[:wrong_key] } || side[:wrong_key]
    end
    @spot_differences_cursor_frozen = false
    SoundManager.play(sound)
    @table_changed = true
  end

  def handle_verb_table_drill_input(key, modifiers = [])
    return true if @test_finished_waiting == true

    raw = key.to_s.sub(/\A:/, '')
    normalized = raw.downcase
    normalized_modifiers = Array(modifiers).map { |modifier| modifier.to_s.downcase }
    has_ctrl = normalized_modifiers.intersect?(%w[ctrl control])

    # Keyboard navigation takes precedence over the last mouse position.
    # Hover returns only after a subsequent mouse-move event.
    navigation_keys = %w[left right h l up down j k home end g page_up pageup page_down pagedown]
    navigation_keys += %w[b f] if has_ctrl
    if navigation_keys.include?(normalized) || %w[tab enter return space].include?(normalized)
      @verb_table_drill_mouse_x = nil
      @verb_table_drill_mouse_y = nil
    end

    rows = Array(@verb_table_drill_rows)
    return true if rows.empty?
    @verb_table_drill_current_idx ||= 0
    @verb_table_drill_revealed ||= {}

    case normalized
    when 'f5'
      SoundManager.play(:toggle)
      test_toggle_pause if respond_to?(:test_toggle_pause)
      true
    when '='
      handle_table_speech({ cards_list: rows, selected_row: @verb_table_drill_current_idx })
      true
    when 'f2'
      current_verb = rows[@verb_table_drill_current_idx]
      table = @library&.selected_verb_table
      active_verbs = active_cards_for_table
      table_row = active_verbs&.index { |verb| verb.equal?(current_verb) }
      if table && !table_row.nil? && respond_to?(:handle_table_edit_verb, true)
        handle_table_edit_verb({
          verb_table: table,
          selected_row: table_row,
          return_to_verb_table_drill: true
        })

        # Match the regular Drill: keep study focus while the edit popup is
        # active so table shortcuts cannot leak through behind the popup.
        @active_focus = :study_focus_mode
        @last_focus = :study_focus_mode
      end
      true
    when 'tab'
      remove_current_verb_table_drill_row
      true
    when 'enter', 'return', "\r", "\n", 'space', ' '
      table = @library&.selected_verb_table
      columns = verb_table_drill_columns(table)
      revealed = (@verb_table_drill_revealed[@verb_table_drill_current_idx] ||= [])
      current_verb = rows[@verb_table_drill_current_idx]
      values = verb_table_drill_values(current_verb, table, columns)
      cursor_key = verb_table_drill_cursor_key(
        current_verb, @verb_table_drill_current_idx, table, columns, revealed, values
      )
      if cursor_key && !revealed.include?(cursor_key)
        revealed << cursor_key
        SoundManager.play(:select)
      elsif cursor_key
        # The selected answer is already visible: move to the next populated
        # answer cell without revealing it yet.
        eligible = verb_table_drill_eligible_keys(current_verb, @verb_table_drill_current_idx, table, columns)
        current_position = eligible.index(cursor_key)
        next_key = current_position && eligible[current_position + 1]
        if next_key
          @verb_table_drill_cursor_keys[@verb_table_drill_current_idx] = next_key
        else
          # End of this row: find the first available answer cell on a later
          # row, wrapping at the end and skipping rows without answer cells.
          next_index = nil
          next_row_key = nil
          1.upto(rows.length - 1) do |offset|
            candidate_index = (@verb_table_drill_current_idx + offset) % rows.length
            candidate_verb = rows[candidate_index]
            candidate_keys = verb_table_drill_eligible_keys(candidate_verb, candidate_index, table, columns)
            unless candidate_keys.empty?
              next_index = candidate_index
              next_row_key = candidate_keys.first
              break
            end
          end
          if next_index
            move_verb_table_drill_selection(next_index)
            @verb_table_drill_cursor_keys[next_index] = next_row_key
            @verb_table_drill_scroll = 0 if next_index.zero?
          end
        end
        SoundManager.play(:select)
      else
        # Rows without answer cells are skipped; the selection wraps at the end.
        next_index = nil
        1.upto(rows.length - 1) do |offset|
          candidate_index = (@verb_table_drill_current_idx + offset) % rows.length
          unless verb_table_drill_eligible_keys(rows[candidate_index], candidate_index, table, columns).empty?
            next_index = candidate_index
            break
          end
        end
        if next_index
          move_verb_table_drill_selection(next_index)
          @verb_table_drill_scroll = 0 if next_index.zero?
        end
      end
      true
    when 'left', 'right', 'h', 'l', 'b', 'f'
      return true if %w[b f].include?(normalized) && !has_ctrl

      table = @library&.selected_verb_table
      columns = verb_table_drill_columns(table)
      index = @verb_table_drill_current_idx
      verb = rows[index]
      revealed = (@verb_table_drill_revealed[index] ||= [])
      eligible = verb_table_drill_eligible_keys(verb, index, table, columns)
      current = verb_table_drill_cursor_key(
        verb, index, table, columns, revealed
      )

      # First horizontal arrow press reveals the selected answer. Once visible,
      # the next horizontal arrow press hides it and resumes horizontal navigation.
      if current && !revealed.include?(current)
        revealed << current
        SoundManager.play(:select)
      else
        # Keep previously revealed cells visible while moving horizontally.
        position = eligible.index(current)
        direction = %w[left h b].include?(normalized) ? -1 : 1
        target_position = position && position + direction
        target_key = if target_position && target_position >= 0 && target_position < eligible.length
                       eligible[target_position]
                     end

        if target_key
          @verb_table_drill_cursor_keys[index] = target_key
          SoundManager.play(:select)
        else
          # Crossing a row boundary wraps through the drill rows, skipping any
          # rows that have no populated answer cells.
          1.upto(rows.length - 1) do |offset|
            candidate_index = (index + (direction * offset)) % rows.length
            candidate_keys = verb_table_drill_eligible_keys(
              rows[candidate_index], candidate_index, table, columns
            )
            next if candidate_keys.empty?

            move_verb_table_drill_selection(candidate_index)
            @verb_table_drill_cursor_keys[candidate_index] =
              direction.positive? ? candidate_keys.first : candidate_keys.last
            if candidate_index < @verb_table_drill_scroll
              @verb_table_drill_scroll = candidate_index
            elsif candidate_index >= @verb_table_drill_scroll + [@verb_table_drill_visible_rows.to_i, 1].max
              @verb_table_drill_scroll = candidate_index - [@verb_table_drill_visible_rows.to_i, 1].max + 1
            end
            SoundManager.play(:select)
            break
          end
        end
      end
      true
    when 'up', 'k', 'down', 'j'
      table = @library&.selected_verb_table
      columns = verb_table_drill_columns(table)
      current_index = @verb_table_drill_current_idx
      current_verb = rows[current_index]
      revealed = (@verb_table_drill_revealed[current_index] ||= [])
      current_key = verb_table_drill_cursor_key(
        current_verb, current_index, table, columns, revealed
      )

      # First arrow press reveals the selected answer. Once visible, the next
      # arrow press hides it and resumes vertical navigation in the same column.
      if current_key && !revealed.include?(current_key)
        revealed << current_key
        SoundManager.play(:select)
      else
        revealed.clear
        direction = %w[up k].include?(normalized) ? -1 : 1

        # Move vertically in the same answer column. Rows showing an em dash
        # in that column are skipped until a populated cell is found.
        1.upto(rows.length - 1) do |offset|
          candidate_index = (current_index + direction * offset) % rows.length
          candidate_keys = verb_table_drill_eligible_keys(
            rows[candidate_index], candidate_index, table, columns
          )
          next unless candidate_key = candidate_keys.find { |key| key == current_key }

          move_verb_table_drill_selection(candidate_index)
          @verb_table_drill_cursor_keys[candidate_index] = candidate_key
          if candidate_index < @verb_table_drill_scroll
            @verb_table_drill_scroll = candidate_index
          elsif candidate_index >= @verb_table_drill_scroll + [@verb_table_drill_visible_rows.to_i, 1].max
            @verb_table_drill_scroll = candidate_index - [@verb_table_drill_visible_rows.to_i, 1].max + 1
          end
          SoundManager.play(:select)
          break
        end
      end
      true
    when 'page_up', 'pageup', 'page-down', 'page_down', 'pagedown'
      page_up = %w[page_up pageup].include?(normalized)
      page_size = [@verb_table_drill_visible_rows.to_i, 1].max
      target_index = @verb_table_drill_current_idx + (page_up ? -page_size : page_size)
      target_index = [[target_index, 0].max, rows.length - 1].min
      move_verb_table_drill_selection(target_index)
      true
    when 'home'
      move_verb_table_drill_selection(0)
      @verb_table_drill_scroll = 0
      true
    when 'end'
      move_verb_table_drill_selection(rows.length - 1)
      true
    when 'g'
      if raw == 'G'
        move_verb_table_drill_selection(rows.length - 1)
      else
        move_verb_table_drill_selection(0)
        @verb_table_drill_scroll = 0
      end
      true
    else
      true
    end
  end

  # Populated answer cells only; the prompt and infinitive columns are never selectable.
  def verb_table_drill_eligible_keys(verb, index, table, columns)
    values = verb_table_drill_values(verb, table, columns)
    prompt_key = verb_table_drill_prompt_key(verb, index, AppConfig.settings.study_strategy)
    columns.filter_map do |column|
      key = column[:key]
      key unless key == :infinitive || key == prompt_key || values[key].to_s.strip.empty?
    end
  end

  # Remove the active drill row and clear its Study flag in the source verb table.
  def remove_current_verb_table_drill_row
    removed_index = @verb_table_drill_current_idx.to_i
    removed_verb = @verb_table_drill_rows[removed_index]
    if removed_verb
      allow_snapshot! if respond_to?(:allow_snapshot!)
      save_history_snapshot if respond_to?(:save_history_snapshot)
      removed_verb.study = false
      @library_dirty = true
    end
    @verb_table_drill_rows.delete_at(removed_index)
    @verb_table_drill_cursor_keys = (@verb_table_drill_cursor_keys || {}).each_with_object({}) do |(index, key), shifted|
      next if index == removed_index

      shifted[index > removed_index ? index - 1 : index] = key
    end
    @verb_table_drill_revealed = (@verb_table_drill_revealed || {}).each_with_object({}) do |(index, revealed), shifted|
      next if index == removed_index

      shifted[index > removed_index ? index - 1 : index] = revealed
    end
    @cards_to_test = @verb_table_drill_rows
    if @verb_table_drill_rows.empty?
      SoundManager.play(:finished, force: true)
      @test_finished_waiting = true
    else
      @verb_table_drill_current_idx = [removed_index, @verb_table_drill_rows.length - 1].min
      SoundManager.play(:exclude)
    end
    @table_changed = true
  end

  # Revealed cells belong only to the row currently being studied.
  def move_verb_table_drill_selection(next_index)
    current_index = @verb_table_drill_current_idx.to_i
    next_index = next_index.to_i
    if next_index != current_index
      @verb_table_drill_revealed ||= {}
      @verb_table_drill_revealed.delete(current_index)
      @verb_table_drill_cursor_keys ||= {}
      @verb_table_drill_cursor_keys.delete(current_index)
      @verb_table_drill_current_idx = next_index
    end
  end
end
