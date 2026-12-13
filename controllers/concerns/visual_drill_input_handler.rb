# frozen_string_literal: true

module VisualDrillInputHandler
  def handle_visual_drill_input(key, modifiers = [])
    return false unless @current_study_mode == :visual_drill
    if @test_finished_waiting == true
      exit_test_study_session if respond_to?(:exit_test_study_session)
      return true
    end
    return true if @cards_to_test.nil? || @cards_to_test.empty?

    key_name = key.to_s.sub(/\\A:/, '').downcase
    case key_name
    when 'tab'
      card = @cards_to_test[@test_current_idx]
      if card
        deck = @library.subjects[@current_subject_idx || 0]
                      &.sources&.[](@current_source_idx || 0)
                      &.decks&.[](@current_deck_idx || 0)
        row = deck&.cards&.index { |item| item.equal?(card) }
        if row
          deck.cards[row].study = false
          @library_dirty = true
        end
        @cards_to_test.delete_at(@test_current_idx)
        if @cards_to_test.empty?
          SoundManager.play(:finished)
          @test_finished_waiting = true
        else
          SoundManager.play(:exclude)
          @test_current_idx = [@test_current_idx, @cards_to_test.length - 1].min
          @test_show_meaning = false
        end
      end
      @table_changed = true
      true
    when 'left'
      @test_current_idx = [@test_current_idx.to_i - 1, 0].max
      @test_show_meaning = false
      @table_changed = true
      true
    when 'right'
      @test_current_idx = [@test_current_idx.to_i + 1, @cards_to_test.length - 1].min
      @test_show_meaning = false
      @table_changed = true
      true
    when 'space', ' ', 'enter', 'return', "\\r", "\\n"
      @test_show_meaning = !@test_show_meaning
      SoundManager.play(:select)
      @table_changed = true
      true
    when 'f5'
      SoundManager.play(:toggle)
      test_toggle_pause
      true
    when 'f4'
      @test_show_context = !@test_show_context
      SoundManager.play(:toggle)
      @table_changed = true
      true
    when 'escape', 'esc'
      exit_test_study_session if respond_to?(:exit_test_study_session)
      true
    else
      false
    end
  end

  def handle_visual_drill_click(x, y)
    return false unless @current_study_mode == :visual_drill
    return false if @test_timer_paused == true
    return false if @cards_to_test.nil? || @cards_to_test.empty?

    if mouse_inside_region?(@visual_drill_previous_hitbox, x, y)
      @test_current_idx = [@test_current_idx.to_i - 1, 0].max
    elsif mouse_inside_region?(@visual_drill_next_hitbox, x, y)
      @test_current_idx = [@test_current_idx.to_i + 1, @cards_to_test.length - 1].min
    else
      return false
    end
    @test_show_meaning = false
    @table_changed = true
    true
  end
end
