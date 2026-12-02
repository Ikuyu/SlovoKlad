module NavigationInputHandler
  private

  def activate_menu_focus
    @sort_indicator_visible = false if @active_focus == :table
    @active_focus = :menu
    @active_menu_idx = 0
    @active_submenu_idx = 0
    @menu_dropdown_open = false

    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
  end

  def handle_navigation_input(key, modifiers = [])
    # Tijdens een actieve studie F3 toestaan voor de handwritten-stijl
    if @active_focus == :study_focus_mode
      if key.to_s.downcase == 'f3'
        toggle_handwritten_font_style
        return true
      end

      return false
    end

    # has_alt = modifiers.include?('alt') || modifiers.include?('meta') || modifiers.include?('option')
    has_ctrl = modifiers.include?('ctrl') || modifiers.include?('control')

    # ENCAPSULATED COUPLING: Route directly into the clean clipboard engine
    return true if handle_flashcard_clipboard_operations(key, has_ctrl)

    is_replace_active =
      @interactively_replacing == true ||
      @active_focus == :replace_mode

    is_deck_active = tree_deck_active?

    focus_before_switch = @active_focus

    consumed = handle_primary_navigation_key(
      key,
      is_replace_active,
      is_deck_active
    )

    # 👉 STAP 2: DE DEFINITIEVE RESET TRIGGER!
    # Als de toets is geconsumeerd én de focus is daadwerkelijk veranderd,
    # dan dwingen we de applicatie om de selecties te wissen en te hertekenen!
    if consumed && @active_focus != focus_before_switch
      # =========================================================================
      # 🌲 JOUW LIFECYCLE INTERCEPTOR
      # 👉 IMPORTANT: Clear all asterisks whenever panels are switched manually.
      # =========================================================================
      if respond_to?(:exit_global_search_mode, true) && %i[tree table menu command_mode].include?(@active_focus)
        exit_global_search_mode
      end

      finalize_navigation_switch(focus_before_switch) if respond_to?(:finalize_navigation_switch, true)
    end

    consumed
  end

  # =========================================================================
  # 📋 UNIVERSAL FLASHCARD CLIPBOARD OPERATIONS ENGINE
  # 👉 Handles bulk copying from tables and isolated pasting into decks.
  # =========================================================================
  def handle_flashcard_clipboard_operations(key, has_ctrl)
    return false unless has_ctrl

    key_char = key.to_s.strip.downcase
    return false unless %w[c v].include?(key_char)

    if key_char == 'c' && @active_focus == :table
      execute_flashcard_table_copy
    elsif key_char == 'v'
      execute_flashcard_deck_paste
    else
      false
    end
  end

  def execute_flashcard_table_copy
    cards = active_cards_for_table
    return true if cards.empty?

    # 🔍 DYNAMISCHE POOL-TRACKING:
    # We kijken of er bulk-gemarkeerde rijen zijn.
    # If the array is empty or nil, use the active cursor index.
    selected_indices = if defined?(@selected_table_rows) && @selected_table_rows && @selected_table_rows.any?
                         @selected_table_rows.map(&:to_i)
                       elsif @table_state && @table_state.respond_to?(:selected) && @table_state.selected
                         [@table_state.selected.to_i]
                       else
                         []
                       end

    # Sanitize the indices and keep them within the deck bounds.
    selected_indices = selected_indices.compact.uniq.select { |idx| idx >= 0 && idx < cards.length }
    return true if selected_indices.empty?

    selected_cards = selected_indices.map { |idx| cards[idx] }.compact
    return true if selected_cards.empty?

    @copied_cards_buffer = Marshal.load(Marshal.dump(selected_cards))

    true
  end

  def execute_flashcard_deck_paste
    is_deck_focused = @tree && @tree.selected_path && @tree.selected_path.size == 3

    unless is_deck_focused
      trigger_system_beep
      return true
    end

    if defined?(@copied_cards_buffer) && @copied_cards_buffer && @copied_cards_buffer.any?
      path = @tree.selected_path
      active_target_deck = nil

      if @library && @library.subjects
        target_sub = @library.subjects.find { |s| s.id.to_s == path[0].to_s }
        target_src = target_sub&.sources&.find { |src| src.id.to_s == path[1].to_s }
        active_target_deck = target_src&.decks&.find { |d| d.id.to_s == path[2].to_s }
      end

      if active_target_deck
        fresh_duplicates = Marshal.load(Marshal.dump(@copied_cards_buffer))

        active_target_deck.cards ||= []
        fresh_duplicates.each { |card| active_target_deck.cards << card }

        @library_dirty = true

        if @library && @library.subjects
          s_idx = @library.subjects.index(target_sub) || 0
          src_idx = target_sub.sources.index(target_src) || 0
          d_idx = target_src.decks.index(active_target_deck) || 0

          @current_subject_idx = s_idx
          @current_source_idx  = src_idx
          @current_deck_idx    = d_idx
        end

        new_total_cards = active_target_deck.cards.length
        new_last_index  = [new_total_cards - 1, 0].max

        @table_state.select(new_last_index) if @table_state && @table_state.respond_to?(:select)

        visible_height = defined?(@table_visible_height) && @table_visible_height.to_i > 0 ? @table_visible_height.to_i : 10
        calculated_offset = [new_total_cards - visible_height, 0].max

        if respond_to?(:set_table_viewport_offset, true)
          set_table_viewport_offset(calculated_offset)
        elsif defined?(@table_viewport_offset)
          @table_viewport_offset = calculated_offset
        end

        @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
      end
    end
    true
  end

  def toggle_handwritten_font_style
    return if defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active?

    settings = AppConfig.settings
    active_card_lang = nil

    if defined?(@current_study_mode) && @current_study_mode && defined?(@cards_to_test) && @cards_to_test
      current_card = @cards_to_test[@test_current_idx]
      active_card_lang = current_card.respond_to?(:language) ? current_card.language : nil
    elsif @active_focus == :table && defined?(@library)
      s_idx = @current_subject_idx || 0
      src_idx = @current_source_idx || 0
      d_idx = @current_deck_idx || 0
      active_deck = @library.subjects[s_idx]&.sources&.[](src_idx)&.decks&.[](d_idx)
      active_card_lang = active_deck.respond_to?(:language) ? active_deck.language : nil
    end

    active_card_lang ||= settings.language || :en
    active_lang_sym = active_card_lang.to_s.gsub(/\A:/, '').to_sym

    SoundManager.play(:toggle)
    settings.toggle_handwritten(active_lang_sym)

    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
  end

  def handle_primary_navigation_key(key, is_replace_active, is_deck_active)
    case key
    when '?'
      open_help_popup
      true
    when ':'
      @statusbar_saved_tree_selection_backup = defined?(@selected_tree_paths) && @selected_tree_paths ? @selected_tree_paths.dup : nil
      @statusbar_saved_table_selection_backup = defined?(@selected_table_rows) && @selected_table_rows ? @selected_table_rows.dup : nil

      @statusbar_saved_tree_selection ||= @statusbar_saved_tree_selection_backup
      @statusbar_saved_table_selection ||= @statusbar_saved_table_selection_backup

      @menu_origin_focus = @active_focus
      @cockpit_panel_anchor = @active_focus
      @active_focus = :command_mode
      @command_mode_visible = true

      if defined?(@statusbar_field) && @statusbar_field
        @statusbar_field.clear if @statusbar_field.respond_to?(:clear)
        @statusbar_field.is_focused = true
      end
      true
    when 't'
      if %i[tree table].include?(@active_focus)
        rotate_application_theme(1)
        true
      else
        false
      end
    when 'T'
      if %i[tree table].include?(@active_focus)
        rotate_application_theme(-1)
        true
      else
        false
      end
    when 'f10', :f10
      @menu_origin_focus = @active_focus
      activate_menu_focus
      true
    when '['
      handle_left_navigation
      true
    when ']'
      handle_right_navigation(is_replace_active, is_deck_active)
      true
    when 'tab', :tab, "\e[Z"
      handle_tab_navigation(is_replace_active, is_deck_active)
      true
    when 'back_tab', :back_tab
      handle_back_tab_navigation(is_replace_active, is_deck_active)
      true
    when 'm'
      rotate_study_strategy
      true
    when 's'
      rotate_marker_symbol
      true
    when 'f3'
      SoundManager.play(:toggle)
      toggle_handwritten_font_style
      true
    when 'c'
      rotate_corner_type
      true
    when 'i'
      toggle_rotation_indicator
      true
    when 'H'
      toggle_mouse_focus_on_hover
      true
    else
      false
    end
  end

  def toggle_rotation_indicator
    settings = AppConfig.settings

    settings.rotation_indicator_enabled = !settings.rotation_indicator_enabled

    if settings.rotation_indicator_enabled
      activate_rotation_indicator(play_sound: false)
    else
      @rotation_indicator_countdown = 0
    end

    SoundManager.play(settings.rotation_indicator_enabled ? :toggle : :off)
    settings.save

    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
  end

  def toggle_alternate_rows
    settings = AppConfig.settings
    settings.alternate_rows_enabled = !settings.alternate_rows_enabled

    SoundManager.play(:toggle)
    settings.save

    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
  end

  def finalize_mouse_panel_switch(focus_before_switch)
    return if focus_before_switch == @active_focus

    if respond_to?(:exit_global_search_mode, true) &&
       %i[tree table menu command_mode].include?(@active_focus)
      exit_global_search_mode
    end

    finalize_navigation_switch(focus_before_switch, play_rotation_indicator: @active_focus != :popup)
  end

  def finalize_navigation_switch(focus_before_switch, play_rotation_indicator: true)
    @last_focus = @active_focus

    context_menu_open = @active_focus == :popup &&
                        @popup&.active? &&
                        @popup.active_popup[:type] == :context_menu

    unless context_menu_open || (@active_focus == :command_mode || focus_before_switch == :command_mode)
      @selected_table_rows = []
      @selected_tree_paths = []
    end

    exit_global_search_mode if defined?(@global_search_active) && @global_search_active && @active_focus != :table

    cleanup_table_search_on_navigation(focus_before_switch)
    cleanup_tree_search_on_navigation(focus_before_switch)

    activate_rotation_indicator if play_rotation_indicator && focus_before_switch != @active_focus

    @sort_indicator_visible = false if @active_focus == :table && focus_before_switch != :table
    @last_focus = @active_focus

    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
  end

  def cleanup_table_search_on_navigation(focus_before_switch)
    return unless %i[table replace_mode].include?(focus_before_switch)

    @sort_indicator_visible = false
    @search_matches = nil
    @search_current_match_idx = nil
    @last_search_query = nil
    @last_replace_text = nil
    @last_case_sensitive = nil
    @last_regex = nil
    return if %i[table replace_mode].include?(@active_focus)

    @interactively_replacing = false
    @replace_action_performed = false
  end

  def cleanup_tree_search_on_navigation(focus_before_switch)
    return unless focus_before_switch == :tree || (focus_before_switch == :replace_mode && @tree_search_matches)

    @tree_search_matches = nil
    @tree_search_current_idx = nil
    @last_tree_search_query = nil
    @interactively_replacing = false if %i[table menu].include?(@active_focus)
  end

  def activate_rotation_indicator(play_sound: true)
    return unless AppConfig.settings.rotation_indicator_enabled

    @rotation_indicator_countdown = 8
    @animation_tick ||= 0
    @rotation_indicator_play_sound = play_sound
    @rotation_indicator_sound_played = false
  end
end