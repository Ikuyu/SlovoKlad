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
    selected_indices = Array(@selected_table_rows).select { |index| index.is_a?(Integer) && index >= 0 && index < verbs.length }.uniq.sort
    if selected_indices.empty?
      trigger_statusbar_message(settings.language_string(:verb_drill_select_rows), type: :info)
      return true
    end

    rows = selected_indices.map { |index| verbs[index] }.compact
    if rows.empty?
      trigger_statusbar_message(settings.language_string(:verb_drill_select_rows), type: :info)
      return true
    end

    @verb_table_drill_rows = rows
    @verb_table_drill_direction = nil
    @verb_table_drill_current_idx = 0
    @verb_table_drill_scroll = 0
    @verb_table_drill_revealed = {}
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
    SoundManager.play(:start, force: true)
    true
  end

  def handle_verb_table_drill_input(key, _modifiers = [])
    return true if @test_finished_waiting == true

    raw = key.to_s.sub(/\A:/, '')
    normalized = raw.downcase

    if @verb_table_drill_direction.nil?
      case normalized
      when '1'
        @verb_table_drill_direction = :infinitive
        SoundManager.play(:select)
      when '2'
        @verb_table_drill_direction = :meaning
        SoundManager.play(:select)
      else
        return true
      end
      return true
    end

    rows = Array(@verb_table_drill_rows)
    return true if rows.empty?
    @verb_table_drill_current_idx ||= 0
    @verb_table_drill_revealed ||= {}

    case normalized
    when 'tab'
      removed_index = @verb_table_drill_current_idx
      @verb_table_drill_rows.delete_at(removed_index)
      @verb_table_drill_revealed = (@verb_table_drill_revealed || {}).each_with_object({}) do |(index, revealed), shifted|
        next if index == removed_index

        shifted[index > removed_index ? index - 1 : index] = revealed
      end
      @cards_to_test = @verb_table_drill_rows
      if @verb_table_drill_rows.empty?
        @test_finished_waiting = true
        SoundManager.play(:finished, force: true)
      else
        @verb_table_drill_current_idx = [@verb_table_drill_current_idx, @verb_table_drill_rows.length - 1].min
        SoundManager.play(:exclude)
      end
      @table_changed = true
      true
    when 'enter', 'return', "\r", "\n", 'space', ' '
      table = @library&.selected_verb_table
      columns = verb_table_drill_columns(table)
      revealed = (@verb_table_drill_revealed[@verb_table_drill_current_idx] ||= [])
      next_column = columns.find do |column|
        key = column[:key]
        key != @verb_table_drill_direction && !revealed.include?(key)
      end
      if next_column
        revealed << next_column[:key]
        SoundManager.play(:select)
      end
      true
    when 'up', 'k'
      move_verb_table_drill_selection([@verb_table_drill_current_idx - 1, 0].max)
      true
    when 'down', 'j'
      move_verb_table_drill_selection([@verb_table_drill_current_idx + 1, rows.length - 1].min)
      true
    when 'home'
      move_verb_table_drill_selection(0)
      @verb_table_drill_scroll = 0
      true
    when 'end'
      move_verb_table_drill_selection(rows.length - 1)
      true
    else
      true
    end
  end
end
