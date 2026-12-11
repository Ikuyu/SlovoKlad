module MenuMouseHandler
  def handle_mouse_menu_click(x, y)
    focus_before_switch = @active_focus
    close_tree_context_menu_for_panel_click

    # The verb-table close control shares the top row with the menu bar.
    # Let the table handler receive clicks inside that control first.
    close_region = @verb_table_close_mouse_region
    if @verb_table_view_active && close_region &&
       x >= close_region[:x] && x < close_region[:x] + close_region[:width] &&
       y >= close_region[:y] && y < close_region[:y] + close_region[:height]
      return false
    end

    # Titel en menubalk activeren allebei het hoofdmenu.
    if y == 0 &&
       ![@verb_table_language_menu_mouse_region, @mode_switch_mouse_region].compact.any? { |region|
         x >= region[:x] && x < region[:x] + region[:width] &&
           y >= region[:y] && y < region[:y] + region[:height]
       }
      focus_before_switch = @active_focus
      clear_panel_selections_for_menu_focus unless @active_focus == :menu
      unless @active_focus == :menu
        @cockpit_panel_anchor = @active_focus
        @menu_origin_focus = @active_focus
      end
      @menu_dropdown_open = false
      @active_submenu_idx = 0
      @active_menu_idx = 0
      close_command_mode_for_mouse(:menu)
      @sort_indicator_visible = false if @active_focus == :table
      @active_focus = :menu
      @last_focus = :menu
      return true
    end

    language_region = @verb_table_language_menu_mouse_region
    if @verb_table_view_active && language_region &&
       x >= language_region[:x] && x < language_region[:x] + language_region[:width] &&
       y >= language_region[:y] && y < language_region[:y] + language_region[:height]
      focus_before_switch = @active_focus
      language_index = MenuBarView.menu_data(self).length
      first_click = @active_focus != :menu || @active_menu_idx != language_index
      unless @active_focus == :menu
        clear_panel_selections_for_menu_focus
        @menu_origin_focus = @active_focus
        @cockpit_panel_anchor = @active_focus
        close_command_mode_for_mouse(:menu)
      end
      @active_focus = :menu
      @last_focus = :menu
      @active_menu_idx = language_index
      @active_submenu_idx = 0
      @menu_dropdown_open = false
      @menu_submenu_pinned = false
      show_verb_table_selector_popup(language_region[:x], language_region[:y]) unless first_click
      return true
    end

    mode_region = @mode_switch_mouse_region
    if mode_region &&
       x >= mode_region[:x] && x < mode_region[:x] + mode_region[:width] &&
       y >= mode_region[:y] && y < mode_region[:y] + mode_region[:height]
      focus_before_switch = @active_focus
      mode_index = MenuBarView.menu_data(self).length + (@verb_table_view_active ? 1 : 0)
      first_click = @active_focus != :menu || @active_menu_idx != mode_index
      unless @active_focus == :menu
        clear_panel_selections_for_menu_focus
        @menu_origin_focus = @active_focus
        @cockpit_panel_anchor = @active_focus
        close_command_mode_for_mouse(:menu)
      end
      @active_focus = :menu
      @last_focus = :menu
      @active_menu_idx = mode_index
      @active_submenu_idx = 0
      @menu_dropdown_open = false
      @menu_submenu_pinned = false
      toggle_main_view unless first_click
      return true
    end

    return false unless y == 1

    activating_menu = @active_focus != :menu
    unless @active_focus == :menu
      focus_before_switch = @active_focus
      clear_panel_selections_for_menu_focus
      @cockpit_panel_anchor = @active_focus
      @menu_origin_focus = @active_focus
      @active_menu_idx = 0
      @menu_dropdown_open = false
      @active_submenu_idx = 0
      close_command_mode_for_mouse(:menu)
      @sort_indicator_visible = false if @active_focus == :table
      @active_focus = :menu
      @last_focus = :menu
      # Keep hit-testing this click to select its header, but do not open it.
    end

    menu_keys = MenuBarView.menu_data(self).keys

    # Klik op een submenu-item voert de bijbehorende actie uit.
    if @menu_dropdown_open && @active_focus == :menu
      current_menu = menu_keys[@active_menu_idx]

      if current_menu
        submenu_items = MenuBarView.menu_data(self).fetch(current_menu, [])
        cursor_x = (MenuBarView::HIGHLIGHT_PADDING ? 3 : 1) +
                   Unicode::DisplayWidth.of("#{current_menu} ›")

        submenu_items.each_with_index do |item, index|
          item_width = Unicode::DisplayWidth.of(" #{item} ")

          if x >= cursor_x && x < cursor_x + item_width
            @active_submenu_idx = index

            current_key = MenuBarView::MENU_DATA.keys[@active_menu_idx]
            submenu_symbols = MenuBarView::MENU_DATA.fetch(current_key, [])
            selected_action_symbol = submenu_symbols[index]

            if selected_action_symbol
              execute_menu_action(selected_action_symbol)

              if @active_focus == :popup
                @menu_dropdown_open = true
              else
                @menu_dropdown_open = false
                @menu_submenu_pinned = false
                @active_submenu_idx = 0
                @active_focus = @menu_origin_focus || @cockpit_panel_anchor || :tree
                @last_focus = @active_focus
              end

              @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
            end

            return true
          end

          cursor_x += item_width + [MenuBarView::MENU_GAP, 3].min
        end
      end
    end

    # Klik op de submenu-kop brengt ons terug naar de hoofdmenubalk.
    if @menu_dropdown_open && @active_focus == :menu
      current_menu = menu_keys[@active_menu_idx]
      header_width = Unicode::DisplayWidth.of("#{current_menu} ›")
      header_start_x = MenuBarView::HIGHLIGHT_PADDING ? 2 : 1

      if x >= header_start_x && x < header_start_x + header_width && y == 1
        @menu_dropdown_open = false
        @menu_submenu_pinned = false
        @active_menu_idx = 0
        @active_submenu_idx = 0
        @active_focus = :menu
        @last_focus = :menu
        return true
      end
    end

    # De eerste menutekst begint na de linker binnenruimte
    cursor_x = 1

    menu_keys.each_with_index do |menu_key, index|
      menu_width = Unicode::DisplayWidth.of(" #{menu_key} ")

      if x >= cursor_x && x < cursor_x + menu_width
        unless @active_focus == :menu
          @cockpit_panel_anchor = @active_focus
          @menu_origin_focus = @active_focus
        end

        if activating_menu
          # First click activates the bar and selects the clicked header,
          # but opening its submenu requires a second click.
          @active_menu_idx = index
          @active_submenu_idx = 0
          @menu_dropdown_open = false
          @menu_submenu_pinned = false
        elsif @menu_dropdown_open && @active_menu_idx == index
          @menu_dropdown_open = false
          @menu_submenu_pinned = false
          @active_menu_idx = 0
        else
          @active_menu_idx = index
          @active_submenu_idx = 0
          @menu_dropdown_open = true
          @active_focus = :menu
          @last_focus = :menu
          # With hover-focus disabled, keep a clicked-open submenu pinned.
          # Mouse movement must not dismiss it when leaving the menu panel.
          @menu_submenu_pinned = !AppConfig.settings.mouse_focus_on_hover
        end

        return true
      end

      cursor_x += menu_width + [MenuBarView::MENU_GAP, 3].min
    end

    # Klik op lege ruimte in de menubalk activeert het hoofdmenu.
    unless @active_focus == :menu
      @cockpit_panel_anchor = @active_focus
      @menu_origin_focus = @active_focus
    end
    @menu_dropdown_open = false
    @menu_submenu_pinned = false
    @active_submenu_idx = 0
    @active_focus = :menu
    @last_focus = :menu

    true
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end

  def handle_mouse_menu_move(x, y)
    focus_before_switch = @active_focus

    # A visible popup normally owns mouse interaction. A pinned, open menu is
    # the exception: its submenu must remain navigable with the mouse.
    menu_navigation_active = @menu_submenu_pinned && @menu_dropdown_open && @active_focus == :menu
    return false if @popup&.active? && !menu_navigation_active
    language_region = @verb_table_language_menu_mouse_region
    if @verb_table_view_active && language_region &&
       x >= language_region[:x] && x < language_region[:x] + language_region[:width] &&
       y >= language_region[:y] && y < language_region[:y] + language_region[:height]
      return false unless AppConfig.settings.mouse_focus_on_hover || @active_focus == :menu

      language_menu_index = MenuBarView.menu_data(self).length
      changed = @active_focus != :menu || @active_menu_idx != language_menu_index
      @active_focus = :menu
      @last_focus = :menu
      @active_menu_idx = language_menu_index
      @active_submenu_idx = 0
      @menu_dropdown_open = false
      return changed
    end

    mode_region = @mode_switch_mouse_region
    if mode_region &&
       x >= mode_region[:x] && x < mode_region[:x] + mode_region[:width] &&
       y >= mode_region[:y] && y < mode_region[:y] + mode_region[:height]
      return false unless AppConfig.settings.mouse_focus_on_hover || @active_focus == :menu

      mode_switch_index = MenuBarView.menu_data(self).length + (@verb_table_view_active ? 1 : 0)
      changed = @active_focus != :menu || @active_menu_idx != mode_switch_index
      @active_focus = :menu
      @last_focus = :menu
      @active_menu_idx = mode_switch_index
      @active_submenu_idx = 0
      @menu_dropdown_open = false
      return changed
    end

    menu_row_y = @mode_switch_mouse_region&.dig(:y) ||
                  @verb_table_language_menu_mouse_region&.dig(:y) || 1
    return false unless y == menu_row_y

    menu_keys = MenuBarView.menu_data(self).keys
    cursor_x = 1

    # Hover-focus applies to the whole main-menu row, not just the labels.
    # This keeps the menu bar reachable in both workspaces, including its
    # blank areas, while preserving the selected item until another is hovered.
    return false unless AppConfig.settings.mouse_focus_on_hover || @active_focus == :menu

    # When a submenu is open, mouse movement selects its items just like
    # the left/right keys do. Keep the submenu open while moving across it.
    if @menu_dropdown_open && @active_focus == :menu
      current_menu = menu_keys[@active_menu_idx]
      return false unless current_menu

      submenu_items = MenuBarView.menu_data(self).fetch(current_menu, [])
      cursor_x += (MenuBarView::HIGHLIGHT_PADDING ? 2 : 0) +
                  Unicode::DisplayWidth.of("#{current_menu} ›")

      submenu_items.each_with_index do |item, index|
        item_width = Unicode::DisplayWidth.of(" #{item} ")

        if x >= cursor_x && x < cursor_x + item_width
          @active_submenu_idx = index
          return true
        end

        cursor_x += item_width + [MenuBarView::MENU_GAP, 3].min
      end

      return false
    end

    # With the main menu visible, moving over an item changes the selected
    # menu exactly as left/right keyboard navigation does; it does not open
    # the submenu. Down or a click can open it.
    menu_keys.each_with_index do |menu_key, index|
      menu_width = Unicode::DisplayWidth.of(" #{menu_key} ")

      if x >= cursor_x && x < cursor_x + menu_width
        unless @active_focus == :menu
          clear_panel_selections_for_menu_focus
          @cockpit_panel_anchor = @active_focus
          @menu_origin_focus = @active_focus
          close_command_mode_for_mouse(:menu)
        end

        changed = @active_focus != :menu || @active_menu_idx != index
        @active_focus = :menu
        @last_focus = :menu
        @active_menu_idx = index
        @active_submenu_idx = 0
        return changed
      end

      cursor_x += menu_width + [MenuBarView::MENU_GAP, 3].min
    end

    # Hovering over empty space in the menu row still gives the menu bar
    # focus, just like hovering over an empty part of another panel.
    unless @active_focus == :menu
      clear_panel_selections_for_menu_focus
      @cockpit_panel_anchor = @active_focus
      @menu_origin_focus = @active_focus
      close_command_mode_for_mouse(:menu)
      @active_focus = :menu
      @last_focus = :menu
    end

    changed = focus_before_switch != @active_focus
    changed
  ensure
    if defined?(focus_before_switch) && focus_before_switch != @active_focus
      finalize_mouse_panel_switch(focus_before_switch)
    end
  end

  def clear_panel_selections_for_menu_focus
    @selected_table_rows = []
    @selection_anchor = nil
    @table_shift_selection_active = false

    @selected_tree_paths = []
    reset_tree_shift_selection if respond_to?(:reset_tree_shift_selection)
  end
end
