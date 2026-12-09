module MenuMouseHandler
  def handle_mouse_menu_click(x, y)
    focus_before_switch = @active_focus
    close_tree_context_menu_for_panel_click

    # Titel en menubalk activeren allebei het hoofdmenu.
    if y == 0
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

    return false unless y == 1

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
      return true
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

        if @active_focus == :menu &&
           @menu_dropdown_open &&
           @active_menu_idx == index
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
    # Een zichtbare popup beheert de muis; hover mag het onderliggende menu niet sluiten.
    return false if @popup&.active?

    focus_before_switch = @active_focus
    pinned_submenu = @menu_submenu_pinned && @menu_dropdown_open && @active_focus == :menu

    # Een vastgezet submenu blijft open buiten de menubalk, maar hover binnen
    # de submenu-items blijft actief zodat de items visueel kunnen reageren.
    if pinned_submenu && y > 2
      return false
    end

    # Buiten het volledige menugebied: focus teruggeven.
    if y > 2
      if @active_focus == :menu || @menu_dropdown_open
        # Without hover-focus, moving outside the menu must not dismiss an
        # explicitly opened submenu or change the active menu focus.
        return false unless AppConfig.settings.mouse_focus_on_hover

        @menu_dropdown_open = false
        @active_submenu_idx = 0

        target = @cockpit_panel_anchor || :tree
        target = :tree if %i[menu popup command_mode].include?(target)

        @active_focus = target
        @last_focus = target

        return true
      end

      return false
    end

    # Binnen het menubalkgebied: hover-focus is niet nodig voor een vastgezet submenu.
    return false unless AppConfig.settings.mouse_focus_on_hover || pinned_submenu

    focus_changed = false

    unless @active_focus == :menu
      focus_before_switch = @active_focus
      clear_panel_selections_for_menu_focus
      @cockpit_panel_anchor = @active_focus
      @menu_origin_focus = @active_focus
      @active_menu_idx = 0
      close_command_mode_for_mouse(:menu)
      @active_focus = :menu
      @last_focus = :menu
      focus_changed = true
    end

    # Submenu staat open: hover over de submenu-items.
    if @menu_dropdown_open && @active_focus == :menu
      return false unless y == 1

      menu_keys = MenuBarView.menu_data(self).keys
      current_menu = menu_keys[@active_menu_idx]
      return false unless current_menu

      submenu_items = MenuBarView.menu_data(self).fetch(current_menu, [])

      cursor_x = (MenuBarView::HIGHLIGHT_PADDING ? 3 : 1) +
                  Unicode::DisplayWidth.of("#{current_menu} ›")

      submenu_items.each_with_index do |item, index|
        item_width = Unicode::DisplayWidth.of(" #{item} ")

        if x >= cursor_x && x < cursor_x + item_width
          if @active_submenu_idx != index
            @active_submenu_idx = index
            return true
          end

          return false
        end

        cursor_x += item_width + [MenuBarView::MENU_GAP, 3].min
      end

      return false
    end

    # Hoofdmenubalk: hover over de hoofdmenu-items.
    return false unless y == 1

    menu_keys = MenuBarView.menu_data(self).keys
    cursor_x = 2

    menu_keys.each_with_index do |menu_key, index|
      menu_width = Unicode::DisplayWidth.of(" #{menu_key} ")

      if x >= cursor_x && x < cursor_x + menu_width
        unless @active_focus == :menu
          @cockpit_panel_anchor = @active_focus
          @menu_origin_focus = @active_focus
        end

        @active_focus = :menu
        @last_focus = :menu
        @active_menu_idx = index
        @active_submenu_idx = 0
        @menu_dropdown_open = true

        return true
      end

      cursor_x += menu_width + [MenuBarView::MENU_GAP, 3].min
    end

    focus_changed
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end

  def clear_panel_selections_for_menu_focus
    @selected_table_rows = []
    @selection_anchor = nil
    @table_shift_selection_active = false

    @selected_tree_paths = []
    reset_tree_shift_selection if respond_to?(:reset_tree_shift_selection)
  end
end
