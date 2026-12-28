require 'uri'

def handle_menu_input(key, _modifiers = [])
  raw_key = key.to_s.downcase
  key_str = raw_key.strip

  # Enter niet eerst strippen, anders verdwijnen \r en \n
  if ["\r", "\n"].include?(raw_key) || key_str == 'enter'
    key_str = 'enter'
  elsif raw_key == "\e" || key_str == 'esc' || key_str == 'escape'
    key_str = 'escape'
  end

  menu_keys = MenuBarView.menu_data(self)

  active_menu_data = MenuBarView.menu_data(self)
  current_translated_key = active_menu_data.keys[@active_menu_idx]
  translated_submenu_items = active_menu_data.fetch(current_translated_key, [])

  # In verb-table mode, the language selector is an additional item immediately
  # before the final view-switch control.
  @active_menu_idx = 0 if @active_menu_idx.nil?
  language_menu_index = @verb_table_view_active ? menu_keys.length : nil
  mode_switch_index = menu_keys.length + (@verb_table_view_active ? 1 : 0)
  @active_menu_idx = @active_menu_idx.clamp(0, mode_switch_index)

  current_key = MenuBarView::MENU_DATA.keys[@active_menu_idx]
  submenu_items_symbols = MenuBarView::MENU_DATA.fetch(current_key, [])

  case key_str
  when 'escape'
    if @menu_dropdown_open
      # Closing a submenu returns the main-menu selection to SlovoKlad.
      @menu_dropdown_open = false
      @active_menu_idx = 0
      @active_submenu_idx = 0
    else
      SoundManager.play(:switch)
      trigger_spinner if respond_to?(:trigger_spinner)
      # OPTIMALISATIE: Grijp terug naar het actieve paneel vòòr het menu!
      # We gebruiken @cockpit_panel_anchor (die bewaart of :tree of :table actief was)
      target = defined?(@cockpit_panel_anchor) && @cockpit_panel_anchor ? @cockpit_panel_anchor : :tree
      target = :tree if %i[menu popup command_mode].include?(target)

      @active_focus = target
      @last_focus   = target

      @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
    end
    return true

  when 'left', 'h'
    if @menu_dropdown_open
      @active_submenu_idx = (@active_submenu_idx - 1) % [translated_submenu_items.length, 1].max
    else
      @active_menu_idx = (@active_menu_idx - 1) % (mode_switch_index + 1)
      @active_submenu_idx = 0
    end
    return true

  when 'right', 'l'
    if @menu_dropdown_open
      @active_submenu_idx = (@active_submenu_idx + 1) % [translated_submenu_items.length, 1].max
    else
      @active_menu_idx = (@active_menu_idx + 1) % (mode_switch_index + 1)
      @active_submenu_idx = 0
    end
    return true

  when 'up', 'k'
    @menu_dropdown_open = false
    @active_submenu_idx = 0

    return true

  when 'down', 'j'
    # The language selector and view switch are standalone main-menu actions.
    if !@menu_dropdown_open && language_menu_index && @active_menu_idx == language_menu_index
      region = @verb_table_language_menu_mouse_region || { x: 0, y: 1 }
      show_verb_table_selector_popup(region[:x], region[:y])
      return true
    end
    return true if !@menu_dropdown_open && @active_menu_idx == mode_switch_index

    # Down from a regular main-menu item opens its submenu.
    @menu_dropdown_open = true
    @active_submenu_idx = 0

    return true

  when 'enter'
    if !@menu_dropdown_open && language_menu_index && @active_menu_idx == language_menu_index
      region = @verb_table_language_menu_mouse_region || { x: 0, y: 1 }
      show_verb_table_selector_popup(region[:x], region[:y])
      return true
    elsif !@menu_dropdown_open && @active_menu_idx == mode_switch_index
      toggle_main_view
      @menu_dropdown_open = false
      @active_focus = @verb_table_view_active ? :table : (@menu_origin_focus || :tree)
      @last_focus = @active_focus
      return true
    elsif @menu_dropdown_open
      selected_action_symbol = submenu_items_symbols[@active_submenu_idx]

      @last_focus = :tree if @last_focus.nil? || @last_focus == :menu

      # Vuur de actie stabiel af (zoals execute_library_save)
      execute_menu_action(selected_action_symbol)

      # =========================================================================
      # DE BRANDMUUR FIX: ANKER EN MENU BEHOUDEN NA SELECTION
      # =========================================================================
      if @active_focus == :popup
        # SCENARIO A: Er is een popup geopend (About / Help).
        # Keep the dropdown rendering in the background.
        @menu_dropdown_open = true
      elsif @active_focus == :command_mode
        # A blocked Quit action must leave the command line focused so the
        # user can explicitly force-quit with :q! if that is what they intend.
        @menu_dropdown_open = false
        @active_submenu_idx = 0
        @command_mode_visible = true
        @last_focus = :command_mode
        restore_command_mode_focus
      else
        # SCENARIO B: Reguliere actie uitgevoerd (Save, Export, Print, Website, etc.)
        # Nu mag het menu direct dicht en keert de besturing direct terug naar de basis!
        @menu_dropdown_open = false
        @active_submenu_idx = 0
        @active_focus       = @menu_origin_focus || :tree
      end
    else
      # Enter op een hoofdmenu-item: open het submenu
      @menu_dropdown_open = true
      @active_submenu_idx = 0
    end

    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
    return true
  end

  false
end

# =========================================================================
# GECORRIGEERDE ACTIE-ROUTER (MAPPING VIA SYMBOLEN)
# Always respond to stable symbols, regardless of the language.
# =========================================================================
def execute_menu_action(action_sym)
  # Preserve the original focus (before opening the menu) as the anchor.
  unless defined?(@menu_origin_focus) && @menu_origin_focus && @menu_origin_focus != :menu
    @menu_origin_focus = defined?(@cockpit_panel_anchor) && @cockpit_panel_anchor ? @cockpit_panel_anchor : :tree
    @menu_origin_focus = :tree if %i[menu popup command_mode].include?(@menu_origin_focus)
  end

  case action_sym
  when :update
    start_manual_update_check
    @active_focus = :command_mode
    @command_mode_visible = true
    @last_focus = :command_mode
    restore_command_mode_focus

  when :about
    @menu_dropdown_open = true if defined?(@menu_dropdown_open)
    show_about_popup
    @active_focus = :popup

  when :settings
    @menu_dropdown_open = true if defined?(@menu_dropdown_open)
    # Preserve the same menu origin as About so closing Credentials restores
    # the pinned menu and submenu instead of jumping back to the underlying panel.
    @focus_before_help = @active_focus unless @focus_before_help == :menu
    @menu_origin_focus ||= :menu if @active_focus == :menu
    show_cloudflare_credentials_popup(generate_after_save: false)
    @active_focus = :popup

  when :quit
    quit_via_command
    if @active_focus == :command_mode
      @restore_command_mode_focus_after_status_message = true
      @command_mode_visible = true
      @last_focus = :command_mode
      restore_command_mode_focus
    end

  when :help
    if respond_to?(:open_help_popup, true)
      @menu_dropdown_open = true
      open_help_popup
      @active_focus = :popup
    end

  when :website
    help_visit_website

  when :mail
    help_compose_support_mail
  end
end

def show_about_popup
  settings = AppConfig.settings

  # =========================================================================
  # 👉 Net als bij Help leggen we hier de actieve menu-toestand vast vòòrdat
  # de pop-up de regie overneemt! Dit lost de Escape-gijzeling per direct op.
  # =========================================================================
  @focus_before_help = @active_focus unless @focus_before_help == :menu
  @menu_origin_focus ||= :menu if @active_focus == :menu
  # =========================================================================

  about_message = format(
    settings.language_string(:about_message),
    app_name: @app_name,
    app_version: @app_version,
    ruby_version: RUBY_VERSION,
    ratatui_ruby_version: Gem.loaded_specs.fetch('ratatui_ruby').version,
    app_copyright_year: @app_copyright_year
  )

  @popup.show(
    type: :info,
    title: " #{settings.language_string(:about_title)} ",
    message: about_message
  )

  # Zet de focus-poort open naar de geopende popup
  @active_focus = :popup
end

def help_visit_website
  url = "https://github.com/Ikuyu/#{@app_name}"

  if RUBY_PLATFORM.match?(/darwin/)
    system('open', url)
  else
    system('xdg-open', url)
  end
end

def help_compose_support_mail
  subject = format(
    AppConfig.settings.language_string(:mail_subject),
    app_name: @app_name
  )

  encoded_subject = URI
                    .encode_www_form_component(subject)
                    .gsub('+', '%20')

  mailto = "mailto:hetlevenkronen@gmail.com?subject=#{encoded_subject}"

  if RUBY_PLATFORM.match?(/darwin/)
    system('open', mailto)
  else
    system('xdg-open', mailto)
  end
end
