module ViewSwitchHandler
  def active_view_switch_symbol
    if @view_switch_animation_expires_at &&
       Process.clock_gettime(Process::CLOCK_MONOTONIC) < @view_switch_animation_expires_at
      return '↔'
    end

    @verb_table_view_active == true ? '⇆' : '⇄'
  end

  def trigger_view_switch_animation
    duration = self.class.const_defined?(:VIEW_SWITCH_ANIMATION_DURATION) ?
                 self.class::VIEW_SWITCH_ANIMATION_DURATION : 0.24
    @view_switch_animation_expires_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + duration
  end

  TABLE_MODE_STATE_IVARS = %i[
    @table_state @selected_table_rows @selection_anchor @table_shift_selection_active
    @table_drag_selecting @table_drag_anchor @table_drag_last_index
    @table_viewport_offset @normal_page_viewport_start @search_page_viewport_start
    @table_visible_height @current_sort_col @current_sort_dir @sort_indicator_visible
    @search_matches @search_current_match_idx @last_search_query @last_replace_text
    @table_case_sensitive @table_regex_mode @table_ignore_accents
    @interactively_replacing @replace_action_performed
    @table_search_regex_signature @table_search_regex_cache @table_mouse_scroll_active
  ].freeze

  def switch_table_mode_state
    @table_mode_state_snapshots ||= {}
    current_mode = @verb_table_view_active ? :verbs : :deck
    target_mode = @verb_table_view_active ? :deck : :verbs

    # The sort marker is transient: never carry it into a saved view snapshot.
    @sort_indicator_visible = false if current_mode == :verbs

    @table_mode_state_snapshots[current_mode] = TABLE_MODE_STATE_IVARS.each_with_object({}) do |ivar, state|
      state[ivar] = instance_variable_get(ivar) if instance_variable_defined?(ivar)
    end

    if (saved = @table_mode_state_snapshots[target_mode])
      TABLE_MODE_STATE_IVARS.each do |ivar|
        if saved.key?(ivar)
          instance_variable_set(ivar, saved[ivar])
        elsif ivar == :@table_state
          instance_variable_set(ivar, RatatuiRuby::TableState.new(0))
        else
          remove_instance_variable(ivar) if instance_variable_defined?(ivar)
        end
      end
    else
      @table_state = RatatuiRuby::TableState.new(0)
      @selected_table_rows = []
      @selection_anchor = nil
      @table_viewport_offset = 0
      @normal_page_viewport_start = 0
      @search_page_viewport_start = 0
      @current_sort_col = :none
      @current_sort_dir = :asc
      @sort_indicator_visible = false
      @search_matches = nil
      @search_current_match_idx = -1
      @last_search_query = nil
      @table_search_regex_signature = nil
      @table_search_regex_cache = nil
    end

    # A workspace switch always ends any multi-selection. Clear both the
    # live state and saved table-mode snapshots so switching back cannot
    # resurrect a selection from the previous workspace.
    clear_workspace_selections

    # Switching between the deck table and verb table is a panel transition.
    # Use the standard activation path so it plays the same switch sound as
    # other panel changes, while respecting the spinner setting.
    activate_spinner if respond_to?(:activate_spinner, true)
  end

  def clear_workspace_selections
    @selected_table_rows = []
    @selection_anchor = nil
    @table_shift_selection_active = false
    @table_drag_selecting = false
    @table_drag_anchor = nil
    @table_drag_last_index = nil

    @table_mode_state_snapshots&.each_value do |state|
      state[:@selected_table_rows] = [] if state.key?(:@selected_table_rows)
      state[:@selection_anchor] = nil if state.key?(:@selection_anchor)
      state[:@table_shift_selection_active] = false if state.key?(:@table_shift_selection_active)
      state[:@table_drag_selecting] = false if state.key?(:@table_drag_selecting)
      state[:@table_drag_anchor] = nil if state.key?(:@table_drag_anchor)
      state[:@table_drag_last_index] = nil if state.key?(:@table_drag_last_index)
    end

    @selected_tree_paths = []
    reset_tree_shift_selection if respond_to?(:reset_tree_shift_selection)
    @tree.refresh_nodes if @tree&.respond_to?(:refresh_nodes)
  end

  # Resolve the panel behind temporary focus locations before entering the
  # verb-table workspace. The menu and command mode are not return targets.
  def verb_table_return_focus_target
    candidates =
      case @active_focus
      when :tree, :table
        [@active_focus]
      when :menu, :command_mode, :popup
        [@menu_origin_focus, @cockpit_panel_anchor, @last_focus]
      else
        [@last_focus, @menu_origin_focus, @cockpit_panel_anchor]
      end

    candidates.find { |focus| %i[tree table].include?(focus) } || :tree
  end

  # Ensure the first visit starts with an English verb table. Once a table
  # exists, Library persists selected_verb_table_id, so subsequent visits
  # restore the last selected language instead of resetting to English.
  # Seed bundled data whenever the active table is entered.
  def seed_active_verb_table_dataset
    return 0 unless @library

    table = @library.selected_verb_table
    unless table
      table = @library.create_verb_table(language: 'en')
      @library_dirty = true
    end
    if table
      AppConfig.settings.last_selected_verb_table_id = table.id
      AppConfig.settings.save
    end
    return 0 unless table && @library.respond_to?(:seed_verb_table_data)

    # Bundled datasets are immutable during this application session. Seed a
    # table only once per session; subsequent panel switches must not reread
    # and re-merge the complete dataset.
    @seeded_verb_table_dataset_keys ||= {}
    dataset_key = [table.id, table.language.to_s.downcase]
    return 0 if @seeded_verb_table_dataset_keys[dataset_key]

    imported_count = @library.seed_verb_table_data(table)
    @seeded_verb_table_dataset_keys[dataset_key] = true
    # Seeding changes the user's verb-table data. Keep it dirty until the user
    # explicitly saves the library, just like edits to decks and the tree.
    @library_dirty = true if imported_count.positive?
    imported_count
  end

  def toggle_main_view
    entering_verb_table = @verb_table_view_active != true
    @verb_table_return_focus = verb_table_return_focus_target if entering_verb_table

    switch_table_mode_state
    @verb_table_view_active = entering_verb_table
    trigger_view_switch_animation
    seed_active_verb_table_dataset if entering_verb_table

    if entering_verb_table
      if @active_focus == :menu
        @active_focus = :table
        @last_focus = :table
      end
    else
      # Leaving the verb-table workspace must hide its transient sort marker,
      # just as leaving the deck table does.
      @sort_indicator_visible = false
      target_focus = @verb_table_return_focus || :tree
      # Command completion also consults this origin after the command runs.
      @menu_origin_focus = target_focus if @active_focus == :command_mode
      @active_focus = target_focus
      @last_focus = target_focus
      @menu_dropdown_open = false
      @menu_submenu_pinned = false
      @verb_table_return_focus = nil
    end

    true
  end

  def activate_verb_table_view
    return true if @verb_table_view_active == true

    @verb_table_return_focus = verb_table_return_focus_target
    switch_table_mode_state
    @verb_table_view_active = true
    @active_focus = :table
    @last_focus = :table
    trigger_view_switch_animation if respond_to?(:trigger_view_switch_animation, true)
    seed_active_verb_table_dataset
    true
  end

  def activate_tree_table_panel(panel)
    return false unless %i[tree table].include?(panel)

    was_verb_table_active = @verb_table_view_active == true
    if was_verb_table_active
      panel = @verb_table_return_focus || panel
      panel = :tree unless %i[tree table].include?(panel)
      switch_table_mode_state
      @sort_indicator_visible = false
    end
    @verb_table_view_active = false
    trigger_view_switch_animation if was_verb_table_active

    previous_focus = @active_focus
    @active_focus = panel
    @last_focus = panel
    @menu_dropdown_open = false
    @menu_submenu_pinned = false
    @active_submenu_idx = 0
    @verb_table_return_focus = nil if was_verb_table_active
    @tree.refresh_nodes if @tree&.respond_to?(:refresh_nodes)

    finalize_navigation_switch(previous_focus) if respond_to?(:finalize_navigation_switch, true)
    true
  end
end
