require_relative '../../lib/ratin_checkbox'

module PopupInputHandler
  public

  def notify_search_replace_no_result(query_text = nil, is_replace = false)
    settings = AppConfig.settings
    message_key = is_replace ? :statusbar_replace_term_not_found : :statusbar_search_term_not_found
    message = settings.language_string(message_key)
    message = "#{message}: “#{query_text}”." unless query_text.to_s.empty?
    trigger_statusbar_message(message, type: :info)
  end

  def wipe_all_search_artifacts
    # 1. Ruim alle actieve lokale tabel-zoekacties en transformatie-registers op
    if @search_matches || @last_search_query
      @search_matches           = nil
      @search_current_match_idx = nil
      @last_search_query        = nil
      @last_replace_text        = nil
      @last_case_sensitive      = nil
      @last_regex               = nil
    end

    # 2. Ruim alle actieve boomstructuur-zoekacties en zijbalk-registers op
    if @tree_search_matches || @last_tree_search_query
      @tree_search_matches     = nil
      @tree_search_current_idx = nil
      @last_tree_search_query  = nil
    end

    # 3. DE NIEUWE SYSTEM-WIDE SEARCH EN STATUSBAR REPARATIE:
    # Clear all state from the All-Decks search here.
    @global_search_active           = false
    @global_search_query            = nil
    @global_search_matches          = []
    @global_search_matched_deck_ids = []
    @global_search_current_idx      = 0
    @global_search_origin_focus     = nil

    # Forceer de interactieve vlaggen ook direct naar de ruststand
    @interactively_replacing        = false
    @replace_action_performed       = false

    # 4. Synchroniseer beide componenten direct om de UI terug te brengen naar monochrome rust
    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)

    # Extra statusbalk-update trigger mocht je framework daar specifiek naar luisteren
    update_statusbar_matches_count if respond_to?(:update_statusbar_matches_count, true)
  end

  def trigger_search_replace_popups(key, has_ctrl, has_alt, has_shift)
    trigger = search_replace_trigger(key, has_ctrl, has_alt, has_shift)
    return false unless trigger # Toets hoort niet bij search/replace, direct afbreken

    return false unless search_replace_popup_allowed?

    origin_focus = @active_focus

    # Bereid de popup-registers voor en open het venster vloeibaar
    prepare_search_replace_popup(origin_focus) if respond_to?(:prepare_search_replace_popup, true)
    show_search_replace_popup(trigger, origin_focus)

    true
  end

  def trigger_context_menu_search_replace(is_replace)
    return false unless %i[tree table].include?(@active_focus)
    return false unless search_replace_popup_allowed?

    origin_focus = @active_focus

    trigger = {
      search: !is_replace,
      replace: is_replace
    }

    prepare_search_replace_popup(origin_focus)
    show_search_replace_popup(trigger, origin_focus)

    true
  end

  def search_replace_popup_allowed?
    has_table_search = @search_matches && @search_matches.any?
    has_tree_search  = defined?(@tree_search_matches) && @tree_search_matches && @tree_search_matches.any?
    is_in_replace    = (@active_focus == :replace_mode) ||
                       (defined?(@interactively_replacing) && @interactively_replacing == true)

    return false if has_table_search || has_tree_search || is_in_replace

    %i[table tree].include?(@active_focus)
  end

  def search_replace_trigger(key, has_ctrl, has_alt, has_shift)
    key_str = key.to_s.strip
    is_pure_f = key_str == 'f' && !has_ctrl && !has_alt && !has_shift
    is_pure_F = key_str == 'F' && !has_ctrl && !has_alt

    is_search = (key == '/' && !has_alt && !has_shift) ||
                (has_ctrl && key_str.downcase == 'f') || is_pure_f
    is_replace = (key == '\\' && !has_alt && !has_shift) ||
                 (has_ctrl && key_str.downcase == 'h') || is_pure_F

    return nil unless is_search || is_replace

    { search: is_search, replace: is_replace }
  end

  def prepare_search_replace_popup(origin_focus)
    @selected_tree_paths = []
    @selected_table_rows = [] if defined?(@selected_table_rows)

    # Als we al in de command_mode-keten zitten, overschrijf @last_focus dan NIET!
    # This tells the popup to return focus to the status bar.
    @last_focus = if defined?(@focus_before_help) && @focus_before_help == :command_mode
                    :command_mode
                  else
                    origin_focus
                  end
  end

  def show_search_replace_popup(trigger, origin_focus)
    is_replace_trigger = trigger[:replace]
    remembered_tree_path = @tree.respond_to?(:selected_path) ? @tree.selected_path : nil

    # Retrieve the language-independent field matrix, which contains :context_title_key.
    popup_fields = build_search_replace_popup_fields(is_replace_trigger)

    # SCHOON EN ENERGIERIEK:
    # Pass an empty title because PopupView.draw_form_popup always replaces it
    # with the correctly translated language string.
    @popup.show(type: :form, title: '', fields: popup_fields) do |data|
      success = process_search_replace_popup_submission(data, is_replace_trigger, origin_focus, remembered_tree_path)
      next false unless success

      true
    end

    @popup.active_popup[:search_context] = :verbs if @verb_table_view_active
    mark_popup_for_input_indicators
    @active_focus = :popup

    true
  end

  def build_search_replace_popup_fields(is_replace_trigger)
    settings = AppConfig.settings

    fields = {
      query: RatinField.new(placeholder: settings.language_string(:search_placeholder))
    }
    if is_replace_trigger
      fields[:replace] =
        RatinField.new(placeholder: settings.language_string(:replace_placeholder))
    end

    fields[:case_sensitive] = RatinCheckbox.new(
      label: settings.language_string(:search_case_sensitive), checked: false
    )
    fields[:regex] = RatinCheckbox.new(
      label: settings.language_string(:search_regex), checked: false
    )

    fields[:ignore_accents] = RatinCheckbox.new(
      label: settings.language_string(:search_ignore_accents), checked: false
    )

    # Add the 'All' checkbox only when the table has focus.
    if !@verb_table_view_active && (@active_focus == :table || @active_focus == :replace_mode && @last_focus == :table)
      fields[:global] = RatinCheckbox.new(
        label: ' All decks', checked: false
      )
    end

    fields # ➔ Bevat nu 100% pure widgets!
  end

  def process_search_replace_popup_submission(data, is_replace_trigger, origin_focus, remembered_tree_path)
    settings = AppConfig.settings
    query_text = popup_field_text(data[:query])
    replace_text = is_replace_trigger ? popup_field_text(data[:replace]) : nil

    # FIX SEARCH/REPLACE POPUP: If the search field is empty, show a warning
    # and pass 'next false' so the popup remains open.
    if query_text.empty?
      @active_focus = :popup
      warn_for_empty_search_query(query_text)

      @active_focus = :popup
      @tree.selected_path = remembered_tree_path if origin_focus == :tree && remembered_tree_path

      @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)

      return false # 🔒 Vertelt het codeblok om open te blijven via next false
    end

    is_case_checked = popup_case_sensitive_value(data[:case_sensitive])
    is_regex_checked = popup_case_sensitive_value(data[:regex])
    is_ignore_accents_checked = popup_case_sensitive_value(data[:ignore_accents])
    is_global_checked = popup_case_sensitive_value(data[:global])

    @tree_regex_mode = is_regex_checked if origin_focus == :tree
    @table_regex_mode = is_regex_checked if origin_focus != :tree
    @tree_ignore_accents = is_ignore_accents_checked if origin_focus == :tree
    @table_ignore_accents = is_ignore_accents_checked if origin_focus != :tree

    begin
      if origin_focus == :tree
        process_tree_search_replace_submission(
          query_text, replace_text, is_replace_trigger, is_case_checked,
          is_ignore_accents_checked, origin_focus, remembered_tree_path
        )
      elsif @verb_table_view_active
        process_verb_table_search_replace_submission(
          query_text, replace_text, is_replace_trigger,
          is_case_checked, is_ignore_accents_checked
        )
      else
        process_table_search_replace_submission(
          query_text, replace_text, is_replace_trigger,
          is_case_checked, is_global_checked
        )
      end

      sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)
      @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
    rescue RegexpError => e
      @active_focus = :popup
      trigger_statusbar_message(
        "#{settings.language_string(:statusbar_invalid_regex)}: #{e.message}",
        type: :warning
      )

      @active_focus = :popup
      @tree.selected_path = remembered_tree_path if origin_focus == :tree && remembered_tree_path
      @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)

      false
    end
  end

  def popup_field_text(field)
    field.respond_to?(:text) ? field.text : field.to_s
  end

  def warn_for_empty_search_query(query_text)
    return unless query_text.empty?

    trigger_statusbar_message(
      "#{AppConfig.settings.language_string(:statusbar_form_error)}: #{AppConfig.settings.language_string(:statusbar_no_query_specified)}.",
      type: :warning
    )
  end

  def popup_case_sensitive_value(raw_case)
    if raw_case.respond_to?(:checked?)
      raw_case.checked?
    elsif raw_case.respond_to?(:active?)
      raw_case.active?
    elsif raw_case.respond_to?(:value)
      [true, :checked].include?(raw_case.value)
    else
      [true, :checked].include?(raw_case) || raw_case.to_s.strip.downcase == 'true'
    end
  end

  def clear_empty_search_replace_state(origin_focus)
    @search_matches = nil
    @search_current_match_idx = nil
    @last_search_query = nil
    @last_replace_text = nil

    @tree_search_matches = nil
    @tree_search_current_idx = nil
    @last_tree_search_query = nil
    @active_focus = origin_focus
    @last_focus = origin_focus
    @interactively_replacing = false
  end

  def process_tree_search_replace_submission(query_text, replace_text, is_replace_trigger, is_case_checked,
                                             is_ignore_accents_checked, origin_focus, remembered_tree_path)
    @last_tree_search_query = query_text
    @last_replace_text = replace_text if is_replace_trigger
    @tree_case_sensitive = is_case_checked
    @tree_ignore_accents = is_ignore_accents_checked
    @tree_search_matches = []
    @tree_search_current_idx = 0

    build_tree_search_matches(query_text, is_case_checked)

    if @tree_search_matches.any?
      activate_tree_search_replace(is_replace_trigger)
    else
      handle_tree_search_no_result(is_replace_trigger, origin_focus, remembered_tree_path)
    end
  end

  def build_tree_search_matches(query_text, is_case_checked)
    regex_mode = !!@tree_regex_mode
    ignore_accents = !!@tree_ignore_accents && !regex_mode

    search_regex = if regex_mode
                     flags = is_case_checked ? 0 : Regexp::IGNORECASE
                     build_user_regex(query_text.to_s, flags)
                   else
                     search_str = normalize_target_scripts(query_text, is_case_checked, ignore_accents)
                     search_str = search_str.downcase unless is_case_checked
                     nil
                   end
    operation_deadline = regex_mode ? regex_operation_deadline : nil

    match_proc = lambda do |name_field|
      norm_field = normalize_target_scripts(name_field, is_case_checked, ignore_accents)

      if regex_mode
        check_regex_operation_deadline!(operation_deadline)
        regex_text = norm_field.unicode_normalize(:nfd)
        regex_text.match?(search_regex)
      else
        norm_field = norm_field.downcase unless is_case_checked
        norm_field.include?(search_str)
      end
    end

    @library.subjects.each do |sub|
      sub_path = [sub.id.to_s]
      @tree_search_matches << sub_path if match_proc.call(sub.name)

      sub.sources.each do |src|
        src_path = sub_path + [src.id.to_s]
        @tree_search_matches << src_path if match_proc.call(src.name)

        src.decks.each do |deck|
          deck_path = src_path + [deck.id.to_s]
          @tree_search_matches << deck_path if match_proc.call(deck.name)
        end
      end
    end
  rescue RegexSafety::OperationTimeout, Regexp::TimeoutError
    @tree_search_matches = []
    notify_regex_timeout
  end

  def activate_tree_search_replace(is_replace_trigger)
    @active_focus = is_replace_trigger ? :replace_mode : :tree
    @last_focus = :tree
    @interactively_replacing = is_replace_trigger
    @replace_action_performed = false if is_replace_trigger

    target_path = @tree_search_matches[@tree_search_current_idx]
    @tree.selected_path = target_path
    expand_tree_search_target(target_path)
    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)

    if respond_to?(:jump_to_absolute_tree_search_index, true)
      jump_to_absolute_tree_search_index(target_path)
    elsif @tree.respond_to?(:visible_nodes) && @tree.visible_nodes && defined?(@tree_state) && @tree_state
      matched_idx = @tree.visible_nodes.index { |node| node[:path] == target_path }
      @tree_state.select(matched_idx || 0)
    end
  end

  def expand_tree_search_target(target_path)
    return unless @tree.respond_to?(:expanded_paths)

    @tree.expanded_paths ||= []
    (1...target_path.length).each do |i|
      parent_path = target_path[0...i]
      @tree.expanded_paths << parent_path unless @tree.expanded_paths.include?(parent_path)
    end
  end

  def handle_tree_search_no_result(is_replace_trigger, origin_focus, remembered_tree_path)
    query_text = @last_tree_search_query
    @tree_search_matches = nil
    @tree_search_current_idx = nil
    @last_tree_search_query = nil
    @last_replace_text = nil if is_replace_trigger
    @active_focus = :tree
    @last_focus = :tree
    @tree.selected_path = remembered_tree_path
    @interactively_replacing = false
    notify_search_replace_no_result(query_text, is_replace_trigger)
  end

  def process_table_search_replace_submission(query_text, replace_text, is_replace_trigger, is_case_checked,
                                              is_global_checked = false)
    @last_search_query = query_text
    @last_replace_text = replace_text if is_replace_trigger
    @table_case_sensitive = is_case_checked
    @search_matches = []
    @search_current_match_idx = 0

    if is_global_checked && is_replace_trigger
      @global_search_case_sensitive = is_case_checked
      @global_search_regex_mode = !!@table_regex_mode
      @global_search_ignore_accents = !!@table_ignore_accents

      perform_global_search(
        query_text,
        case_sensitive: is_case_checked,
        regex_mode: !!@table_regex_mode,
        ignore_accents: !!@table_ignore_accents
      )

      if @global_search_matches.any?
        @active_focus = :replace_mode
        @last_focus = :table
        @interactively_replacing = true
        return
      end

      handle_table_search_no_result(true)
      return
    end

    cards_to_search = is_global_checked ? all_cards_in_all_decks : active_cards_for_search

    build_table_search_matches(
      cards_to_search, query_text, is_case_checked, @table_ignore_accents
    )

    if @search_matches.any?
      activate_table_search_replace(is_replace_trigger)
    else
      handle_table_search_no_result(is_replace_trigger)
    end
  end

  def process_verb_table_search_replace_submission(query_text, replace_text, is_replace_trigger,
                                                     is_case_checked, ignore_accents)
    verb_table = @library&.selected_verb_table
    verbs = Array(verb_table&.verbs)
    @last_search_query = query_text
    @last_replace_text = replace_text if is_replace_trigger
    @table_case_sensitive = is_case_checked
    @table_ignore_accents = ignore_accents
    @search_matches = []
    @search_current_match_idx = 0

    regex = if @table_regex_mode
              build_user_regex(query_text.to_s, is_case_checked ? 0 : Regexp::IGNORECASE)
            else
              build_script_insensitive_regex(query_text, is_case_checked, ignore_accents)
            end
    operation_deadline = @table_regex_mode ? regex_operation_deadline : nil

    verbs.each_with_index do |verb, index|
      searchable_values = [verb.infinitive, verb.meaning, *verb_form_strings(verb.forms)]
      matched = searchable_values.any? do |value|
        check_regex_operation_deadline!(operation_deadline) if @table_regex_mode
        value.to_s.unicode_normalize(:nfd).match?(regex)
      end
      @search_matches << index if matched
    end

    if @search_matches.any?
      activate_table_search_replace(is_replace_trigger)
    else
      handle_table_search_no_result(is_replace_trigger)
    end
  rescue RegexSafety::OperationTimeout, Regexp::TimeoutError
    @search_matches = []
    notify_regex_timeout
    false
  end

  def verb_form_strings(value)
    case value
    when Hash
      value.values.flat_map { |item| verb_form_strings(item) }
    when Array
      value.flat_map { |item| verb_form_strings(item) }
    when String
      [value]
    else
      []
    end
  end

  def active_cards_for_search
    s_idx = @current_subject_idx || 0
    src_idx = @current_source_idx || 0
    d_idx = @current_deck_idx || 0

    begin
      @library.subjects[s_idx].sources[src_idx].decks[d_idx].cards
    rescue StandardError
      @active_cards || []
    end
  end

  def build_table_search_matches(cards_to_search, query_text, is_case_checked, ignore_accents = false)
    regex_mode = !!@table_regex_mode

    search_regex = if regex_mode
                     flags = is_case_checked ? 0 : Regexp::IGNORECASE
                     build_user_regex(query_text.to_s, flags)
                   else
                     build_script_insensitive_regex(query_text, is_case_checked, ignore_accents)
                   end
    operation_deadline = regex_mode ? regex_operation_deadline : nil

    cards_to_search.each_with_index do |card, idx|
      fields = [card.term.to_s, card.context.to_s, card.meaning.to_s].map { |value| value.unicode_normalize(:nfd) }
      match_found = fields.any? do |field_text|
        check_regex_operation_deadline!(operation_deadline) if regex_mode
        field_text.match?(search_regex)
      end
      @search_matches << idx if match_found
    end
  rescue RegexSafety::OperationTimeout, Regexp::TimeoutError
    @search_matches = []
    notify_regex_timeout
  end

  def activate_table_search_replace(is_replace_trigger)
    @active_focus = is_replace_trigger ? :replace_mode : :table
    @last_focus = :table
    @interactively_replacing = is_replace_trigger
    @table_state.select(@search_matches[@search_current_match_idx]) if defined?(@table_state) && @table_state
  end

  def handle_table_search_no_result(is_replace_trigger)
    query_text = @last_search_query
    @search_matches = nil
    @search_current_match_idx = nil
    @last_search_query = nil
    @last_replace_text = nil if is_replace_trigger
    @active_focus = :table
    @last_focus = :table
    @interactively_replacing = false
    @replace_action_performed = false
    notify_search_replace_no_result(query_text, is_replace_trigger)
  end

  private

  def handle_popup_input(key, modifiers = [])
    return false unless @popup&.active_popup

    raw_key_str = key.to_s
    is_space_key = raw_key_str == ' ' || raw_key_str.downcase == 'space' || key == :space
    key_str = if raw_key_str == "\t"
                'tab'
              elsif ["\e[Z", "\e[z"].include?(raw_key_str)
                'backtab'
              else
                is_space_key ? 'space' : raw_key_str.strip.downcase
              end
    is_escape = %w[esc escape \e].include?(key_str) || key == :escape
    is_enter  = %w[enter \r \n].include?(key_str) || key == :enter

    popup_type = begin
      @popup.active_popup[:type]
    rescue StandardError
      nil
    end

    # Route Tab navigation directly while a form popup is active. This keeps
    # keyboard focus cycling reliable after transient overlays (such as the
    # Cloudflare tooltip) have been dismissed.
    if popup_type == :form && %w[tab backtab shift+tab shift_tab].include?(key_str)
      popup = @popup.active_popup
      fields = popup[:fields] || {}
      field_keys = fields.keys
      field_keys << :cloudflare_info if popup[:form_heading] == 'Cloudflare'
      current_key = popup[:form_focus] || field_keys.first
      reverse = %w[backtab shift+tab shift_tab].include?(key_str) ||
                Array(modifiers).map { |mod| mod.to_s.downcase }.include?('shift')
      cycle_form_field(popup, fields, field_keys, current_key, reverse ? -1 : 1)
      return true
    end

    if popup_type == :form && key_str == 'f10' &&
       Array(modifiers).map { |mod| mod.to_s.downcase }.include?('shift')
      return handle_form_popup_context_menu_keyboard
    end

    is_menu_popup = %i[help study_session_help].include?(popup_type) ||
                    (popup_type == :info && @popup.active_popup[:restore_focus].nil?)
    form_menu_overlay = @popup.active_popup[:form_context_menu]
    is_form_context_menu = !form_menu_overlay.nil?
    is_context_menu = popup_type == :context_menu || is_form_context_menu

    if is_context_menu
      popup = form_menu_overlay || @popup.active_popup
      submenu_open = !(popup[:submenu_items] || []).empty?
      submenu_has_mouse_selection = popup[:submenu_hovered] == true

      case key_str
      when 'up'
        if submenu_open && submenu_has_mouse_selection
          count = popup[:submenu_items].length
          if count > 0
            popup[:submenu_selected_index] =
              (popup[:submenu_selected_index].to_i - 1) % count
          end
        else
          popup[:submenu_items] = []
          popup[:submenu_hovered] = false
          move_context_menu_selection(-1)
        end
        return true

      when 'down'
        if submenu_open && submenu_has_mouse_selection
          count = popup[:submenu_items].length
          if count > 0
            popup[:submenu_selected_index] =
              (popup[:submenu_selected_index].to_i + 1) % count
          end
        else
          popup[:submenu_items] = []
          popup[:submenu_hovered] = false
          move_context_menu_selection(1)
        end
        return true

      when 'right'
        unless submenu_open
          action = popup[:actions][popup[:selected_index].to_i]
          configure_context_menu_submenu(popup, action)
        end
        return true

      when 'left'
        if submenu_open
          popup[:submenu_items] = []
          popup[:submenu_actions] = []
          popup[:submenu_hovered] = false
        end
        return true

      when 'enter'
        if submenu_open
          if popup[:submenu_hovered] == true
            index = popup[:submenu_selected_index].to_i
            submenu_action = popup[:submenu_actions][index]
            source = popup[:context_menu_source]

            @popup.close

            if source == :table
              @active_focus = :table
              @last_focus = :table

              selected_parent_action = popup[:actions][popup[:selected_index].to_i]
              if selected_parent_action == :sort_submenu
                handle_table_sorting(submenu_action)
                @active_focus = :table
                @last_focus = :table
              else
                process_key_input(submenu_action, ['alt'])
              end
            else
              selected_node = @context_menu_node
              @active_focus = :tree
              @last_focus = :tree
              @context_menu_node = nil

              @tree.selected_path = selected_node[:path]
              sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)

              process_key_input(submenu_action, ['alt'])
            end
          end
        else
          action = popup[:actions][popup[:selected_index].to_i]

          if %i[study_submenu sort_submenu].include?(action)
            configure_context_menu_submenu(popup, action)
          elsif popup[:context_menu_source] == :form
            perform_form_context_menu_action(action)
            restore_form_popup_after_context_menu
          elsif popup[:context_menu_source] == :study_session
            @popup.close
            handle_study_session_exit(:escape, [], true)
          elsif popup[:context_menu_source] == :tree && action == :generate_tree_contexts
            @popup.close
            @active_focus = :tree
            @last_focus = :tree
            request_tree_context_generation
          elsif popup[:context_menu_source] == :table &&
                !popup[:verb_table_context] && action == :generate_contexts
            @popup.close
            @active_focus = :table
            @last_focus = :table
            request_deck_context_generation
          elsif popup[:context_menu_source] == :verb_table_selector
            selected_index = popup[:selected_index].to_i
            language = popup[:verb_table_languages]&.[](selected_index)
            table_id = popup[:verb_table_table_ids]&.[](selected_index)
            @popup.close
            table_id ? select_verb_table_by_id(table_id) : apply_selected_verb_table_language(language)
          elsif popup[:context_menu_source] == :table && popup[:verb_table_context] && action == :fill_verb_meanings
            @popup.close
            @active_focus = :table
            @last_focus = :table
            request_verb_table_meaning_fill
          elsif %i[tree table].include?(popup[:context_menu_source]) && %i[reset dedup].include?(action)
            context_source = popup[:context_menu_source]
            @popup.close
            @active_focus = context_source
            @last_focus = context_source
            action == :reset ? perform_reset : perform_dedup
          else
            @popup.close
            @active_focus = popup[:context_menu_source] == :table ? :table : :tree
            @last_focus = @active_focus
          end
        end
        return true
      end
    end
    # =========================================================================
    # FIX 1: CONTEXT-AWARE ESCAPE & ANNULEER BRANDMUUR (HERSTELT FOCUS LOEPZUIVER)
    # =========================================================================
    if is_escape
      popup = @popup.active_popup if @popup.respond_to?(:active_popup)
      if popup && popup[:cloudflare_tooltip_visible]
        popup[:cloudflare_tooltip_visible] = false
        @active_focus = :popup
        return true
      end
      context_menu_source = if popup && popup[:form_context_menu]
                               :form
                             elsif popup && popup[:type] == :context_menu
                               popup[:context_menu_source]
                             end

      if is_context_menu && context_menu_source == :form
        restore_form_popup_after_context_menu
      else
        @popup.close if @popup.respond_to?(:close)
        if context_menu_source == :study_session
          @active_focus = :study_focus_mode
          @last_focus = :study_focus_mode
        end
      end
      @show_help = false if defined?(@show_help)

      # A Table context menu must always return to the Table. Do this before
      # the generic command-mode/help restoration checks, whose stale focus
      # markers can otherwise redirect Escape to another panel.
      if is_context_menu && %i[table verb_table_selector].include?(context_menu_source)
        @active_focus = :table
        @last_focus = :table
        @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
        return true
      end

      if (defined?(@last_focus) && @last_focus == :command_mode) ||
         (defined?(@focus_before_help) && @focus_before_help == :command_mode)

        @active_focus = :command_mode
        @command_mode_visible = true

        # Behoud de oorspronkelijke bestemming (:table of :tree).
        # @last_focus mag hier niet de oorspronkelijke bestemming vervangen.

        @statusbar_field.is_focused = true if defined?(@statusbar_field) && @statusbar_field

        @focus_before_help = nil if defined?(@focus_before_help)
      elsif popup_type == :study_session_help || (popup && popup[:return_to_verb_table_drill] == true)
        @active_focus = :study_focus_mode
        @last_focus = :study_focus_mode
      elsif @verb_table_view_active == true && !is_context_menu
        @active_focus = :table
        @last_focus = :table
      elsif is_context_menu
        @active_focus = context_menu_source == :form ? :popup : (context_menu_source || :tree)
        @last_focus = @active_focus
      elsif popup_type == :help
        if defined?(@focus_before_help) && @focus_before_help == :menu
          @active_focus = :menu
          @last_focus = @menu_origin_focus || :tree
          @menu_dropdown_open = true if defined?(@menu_dropdown_open)
          @menu_submenu_pinned = true
        else
          start_target =
            if defined?(@cockpit_panel_anchor) && @cockpit_panel_anchor
              @cockpit_panel_anchor
            elsif defined?(@focus_before_help) && @focus_before_help &&
                  @focus_before_help != :menu
              @focus_before_help
            elsif defined?(@menu_origin_focus) && @menu_origin_focus &&
                  @menu_origin_focus != :menu
              @menu_origin_focus
            else
              :tree
            end

          start_target = :tree if %i[menu popup command_mode].include?(start_target)

          @menu_dropdown_open = false if defined?(@menu_dropdown_open)
          @active_submenu_idx = 0 if defined?(@active_submenu_idx)
          @active_focus = start_target
          @last_focus = start_target
        end

        @focus_before_help = nil if defined?(@focus_before_help)

      elsif is_menu_popup
        @active_focus = :menu
        @last_focus = @menu_origin_focus || :tree
        @menu_dropdown_open = true if defined?(@menu_dropdown_open)
        @menu_submenu_pinned = true if defined?(@menu_submenu_pinned) &&
                                       defined?(@focus_before_help) && @focus_before_help == :menu
      else
        # Reguliere formulieren vallen terug op hun historische focus
        @active_focus = defined?(@last_focus) && @last_focus != :popup ? @last_focus : :tree
      end

      @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
      return true
    end

    if is_enter && is_menu_popup
      @popup.close
      @show_help = false if defined?(@show_help)

      # Bepaal het absolute startpaneel van vóór het menu-bezoek
      start_target = defined?(@cockpit_panel_anchor) && @cockpit_panel_anchor ? @cockpit_panel_anchor : nil
      start_target ||= defined?(@menu_origin_focus) && @menu_origin_focus && @menu_origin_focus != :menu ? @menu_origin_focus : :tree
      start_target = :tree if %i[menu popup command_mode].include?(start_target)

      # HARD-OVERRIDE BRANDMUUR: We zetten de dropdown DIRECT uit en
      # overschrijven alle menu-registers met de startpositie.
      # Dit blokkeert elke poging van handle_menu_input om de focus te kapen!
      @menu_dropdown_open = false if defined?(@menu_dropdown_open)
      @active_submenu_idx = 0 if defined?(@active_submenu_idx)
      @menu_origin_focus  = start_target if defined?(@menu_origin_focus)
      @cockpit_panel_anchor = start_target if defined?(@cockpit_panel_anchor)
      @focus_before_help = start_target if defined?(@focus_before_help)

      @active_focus = start_target
      @last_focus   = start_target

      @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)

      # We retourneren true en sluiten de keten onmiddellijk af voor dit frame!
      return true
    end

    popup = @popup.active_popup
    if popup[:custom_verb_table_delete_confirmation]
      if key_str == 'y'
        @popup.submit
        @active_focus = :table
        @last_focus = :table
        return true
      elsif key_str == 'n'
        @popup.close
        @active_focus = :table
        @last_focus = :table
        return true
      end
      return true
    end

    # =========================================================================
    # DETAILED ROUTING: Geef overige toetsen (zoals typen) door aan sub-handlers
    # =========================================================================
    return true if process_help_keys(key, modifiers) || process_form_keys(key, modifiers)

    # =========================================================================
    # ALGEMENE FALLBACK ACTIES (Voor simpele Info of Confirm popups zonder invoervelden)
    # =========================================================================
    case key_str

    when 'enter', "\r", "\n"
      # Algemene fallback voor Enter op Info/Confirm popupss
      @active_focus = @last_focus
      @popup.submit if @popup.respond_to?(:submit)
      if !@popup.active? && @verb_table_view_active == true
        @active_focus = :table
        @last_focus = :table
      end
      return true
    end

    false # Toets niet herkend door de popup-omgeving, laat het systeem het weten
  end

  def process_help_keys(key, modifiers = [])
    popup = @popup&.active_popup
    return false unless popup && %i[help study_session_help].include?(popup[:type])

    mods = normalize_popup_modifiers(modifiers)
    raw_string = key.to_s
    is_space = raw_string == ' ' || raw_string.downcase == 'space' || key == :space
    key_raw = is_space ? 'space' : raw_string.strip.sub(/\A:/, '')
    key_down = key_raw.downcase

    # The study help menu is deliberately a single, fixed help page.
    return true if popup[:type] == :help && switch_help_tab(popup, key_down, mods, key_raw)

    scroll_state = help_scroll_state(popup)
    handle_help_scroll_key(popup, key_raw, key_down, mods, scroll_state)
  end

  def normalize_popup_modifiers(modifiers)
    mods = Array(modifiers).map { |m| m.to_s.downcase }
    {
      ctrl: mods.include?('ctrl') || mods.include?('control') || mods.include?('control'),
      shift: mods.include?('shift'),
      alt: mods.include?('alt') || mods.include?('option') || mods.include?('meta'  def switch_help_tab(popup, key_down, mods = {}, key_raw = key_down)
    settings = AppConfig.settings

    tabs = {
      '1' => :help_main,
      '2' => :help_startup_screen,
      '3' => :help_main_screen,
      '4' => :help_commands,
      '5' => :help_library,
      '6' => :help_deck,
      '7' => :help_verbs,
      '8' => :help_study,
      '9' => :help_input_fields
    }
    titles = {
      help_main: :help_main_title,
      help_startup_screen: :help_startup_screen_title,
      help_main_screen: :help_main_screen_title,
      help_commands: :help_commands_title,
      help_library: :help_library_title,
      help_deck: :help_deck_title,
      help_verbs: :help_verbs_title,
      help_study: :help_study_title,
      help_input_fields: :help_input_fields_title
    }

    tab_keys = tabs.values
    current_tab = titles.key do |title_key|
      popup[:title].to_s.strip == settings.language_string(title_key).to_s
    end
    current_index = tab_keys.index(current_tab) || 0
    ctrl = mods[:ctrl] == true
    previous_key = %w[left h].include?(key_down) && !ctrl
    next_key = %w[right l].include?(key_down) && !ctrl
    previous_key ||= key_raw == "\x02" || (ctrl && key_down == 'b')
    next_key ||= key_raw == "\x06" || (ctrl && key_down == 'f')

    target_index = if previous_key
                     current_index - 1
                   elsif next_key
                     current_index + 1
                   elsif tabs.key?(key_down)
                     tabs.values.index(tabs[key_down])
                   else
                     return false
                   end

    # Keep navigation bounded; do not wrap from the first to last tab.
    return true unless target_index.between?(0, tab_keys.length - 1)

    message_key = tab_keys[target_index]
    popup[:title] = " #{settings.language_string(titles[message_key])} "
    popup[:message] = settings.language_string(message_key)
    popup[:scroll_y] = 0

    # Reset stale multi-page tracking indicators after changing help topics.
    @popup_current_page = 1 if instance_variable_defined?(:@popup_current_page)
    @popup_total_pages  = 1 if instance_variable_defined?(:@popup_total_pages)

    if defined?(App) && App
      App.instance_variable_set(:@popup_current_page, 1)
      App.instance_variable_set(:@popup_total_pages, 1)
    end

    true
  end

   true
  end

  def help_scroll_state(popup)
    scrollable_height = [
      popup[:scrollable_height].to_i,
      1
    ].max

    max_scroll = [
      popup[:max_scroll].to_i,
      0
    ].max

    current_scroll = [
      [popup[:scroll_y].to_i, 0].max,
      max_scroll
    ].min

    {
      half_page_step: [scrollable_height / 2, 1].max,
      max_scroll: max_scroll,
      current_scroll: current_scroll
    }
  end

  def help_popup_height(popup, needed_box_height, max_terminal_box_height)
    if %i[help study_session_help].include?(popup[:type])
      calculated = needed_box_height <= max_terminal_box_height ? needed_box_height : max_terminal_box_height
      [calculated, 7].max
    else
      [needed_box_height, 5].max
    end
  end

  def handle_help_scroll_key(popup, key_raw, key_down, mods, state)
    if help_page_up_key?(key_raw, key_down, mods)
      popup[:scroll_y] = [state[:current_scroll] - state[:half_page_step], 0].max
    elsif help_page_down_key?(key_raw, key_down, mods)
      popup[:scroll_y] = [state[:current_scroll] + state[:half_page_step], state[:max_scroll]].min
    elsif key_down == 'home' || (key_raw == 'g' && !mods[:shift])
      popup[:scroll_y] = 0
    elsif key_down == 'end' || key_raw == 'G' || (key_raw == 'g' && mods[:shift])
      popup[:scroll_y] = state[:max_scroll]
    elsif help_line_up_key?(key_down, mods)
      popup[:scroll_y] = [state[:current_scroll] - 1, 0].max
    elsif help_line_down_key?(key_down, mods)
      popup[:scroll_y] = [state[:current_scroll] + 1, state[:max_scroll]].min
    else
      return false
    end

    true
  end

  def handle_mouse_help_scroll(popup, direction)
    return false unless %i[help study_session_help].include?(popup[:type])

    state = help_scroll_state(popup)
    delta = direction == :up ? -1 : 1

    popup[:scroll_y] = [
      state[:current_scroll] + delta,
      0
    ].max

    popup[:scroll_y] = [
      popup[:scroll_y],
      state[:max_scroll]
    ].min

    true
  end

  def help_page_up_key?(key_raw, key_down, mods)
    (key_down == 'u' && mods[:ctrl]) ||
      %w[page_up pageup].include?(key_down) ||
      key_raw == "\x15"
  end

  def help_page_down_key?(key_raw, key_down, mods)
    (key_down == 'd' && mods[:ctrl]) ||
      %w[page_down pagedown].include?(key_down) ||
      %w[space].include?(key_down) || # Spatiebalk-string herkenning
      key_raw == ' ' || key_raw == :space || # Rauwe spatie-karakters en symbolen
      key_raw == "\x04"
  end

  def help_line_up_key?(key_down, mods)
    (key_down == 'p' && mods[:ctrl]) || (%w[up k].include?(key_down) && !mods[:shift] && !mods[:ctrl])
  end

  def help_line_down_key?(key_down, mods)
    (key_down == 'n' && mods[:ctrl]) || (%w[down j].include?(key_down) && !mods[:shift] && !mods[:ctrl])
  end

  def process_form_keys(key, modifiers)
    return false unless active_form_popup?

    popup = @popup.active_popup
    fields = popup[:fields] || {}
    field_keys = fields.keys
    field_keys << :cloudflare_info if popup[:form_heading] == 'Cloudflare'
    popup[:form_focus] ||= field_keys.first
    current_key = popup[:form_focus]
    current_field = fields[current_key]

    focus_form_fields(fields, current_key)
    mods = normalize_form_modifiers(modifiers)
    raw_key_str = key.to_s
    # Ratatui key events may stringify printable keys as Char('n') rather
    # than "n". Normalize those wrappers before shortcut matching.
    char_match = raw_key_str.match(/\A(?:Char|char)\(['"](.?)['"]\)\z/)
    key_token = char_match ? char_match[1] : raw_key_str.strip.sub(/\A:/, '')
    # Terminals may report Ctrl+N/Ctrl+P as control bytes rather than a
    # printable character plus a modifier. Normalize both representations.
    key_down = if ["\t", "shift+tab", "shift_tab"].include?(raw_key_str.downcase) ||
                  key_token.casecmp('tab').zero?
                 'tab'
               elsif ["\e[Z", "\e[z"].include?(raw_key_str) ||
                     %w[backtab back_tab shift+backtab shift_backtab].include?(key_token.downcase)
                 'backtab'
               elsif raw_key_str == "\x0e"
                 'n'
               elsif raw_key_str == "\x10"
                 'p'
               else
                 key_token.downcase
               end
    mods[:shift] = true if %w[backtab shift+tab shift_tab].include?(raw_key_str.downcase) ||
                           %w[shift+backtab shift_backtab].include?(key_token.downcase)
    mods[:ctrl] = true if ["\x0e", "\x10"].include?(raw_key_str)

    return true if alt_enter_key?(key_down, mods)

    result = handle_form_primary_key(key, key_down, mods, popup, fields, field_keys, current_key)
    return result unless result == :continue
    return true if current_key == :cloudflare_info

    # FIX PART 1: Als het een pure letter/karakter is (lengte 1, zoals J of K),
    # is het GEEN systeem- of navigatietoets, maar pure tekst.
    # We onderscheppen hem hier direct om Emacs-gijzeling te voorkomen.
    if key_token.length == 1 && !mods[:ctrl] && !mods[:alt] && current_field
      # Vertaal de toets naar het exacte karakter (Shift zorgt al voor de hoofdletter J/K in key_str)
      # We poetsen 'shift' uit de modifiers zodat de interne engine niet denkt dat het een macro is!
      clean_mods = Array(modifiers).map { |m| m.to_s.downcase }
      clean_mods.delete('shift')

      # Probeer de toets eerst op de gestandaardiseerde TUI-manier aan tebieden
      if current_field.respond_to?(:handle_key)
        # Sommige RatinFields willen net als de statusbalk het 'Char(...)' formaat:
        current_field.handle_key("Char('#{key_token}')", clean_mods)
        return true
      end
    end

    if form_system_or_navigation_key?(key_down)
      return handle_form_system_key(key, modifiers, key_down, popup, fields, field_keys, current_key,
                                    current_field)
    end

    inject_form_text(current_field, key, modifiers)
  end

  def handle_form_popup_context_menu(x, y, preserve_cursor: false)
    return false unless active_form_popup?

    popup = @popup.active_popup
    region = (popup[:mouse_form_field_regions] || []).find do |item|
      x >= item[:x] && x < item[:x] + item[:width] &&
        y >= item[:y] && y < item[:y] + item[:height]
    end
    return false unless region

    fields = popup[:fields] || {}
    field = fields[region[:key]]
    return false unless field

    popup[:form_focus] = region[:key]
    focus_form_fields(fields, region[:key])

    # A right-click inside an existing selection keeps that selection intact.
    if field.selection_ranges.empty? && !preserve_cursor
      alignment = field.text.to_s.empty? || field.direction.to_s != 'rtl' ? :left : :right
      field.place_cursor_at_visual_column(
        x - region[:x], region[:width], alignment: alignment, selecting: :begin
      )
    end

    ranges = field.selection_ranges
    has_selection = !ranges.empty?

    settings = AppConfig.settings
    menu = {
      title: '',
      type: :context_menu,
      alignment: :left
    }
    menu[:items] = [
      settings.language_string(:form_context_cut),
      settings.language_string(:form_context_copy),
      settings.language_string(:form_context_paste)
    ]
    menu[:actions] = [:cut, :copy, :paste]
    menu[:disabled_actions] = has_selection ? [] : %i[cut copy]
    menu[:selected_index] = has_selection ? 0 : 2
    menu[:submenu_items] = []
    menu[:submenu_options] = []
    menu[:submenu_actions] = []
    menu[:submenu_hovered] = false
    menu[:x] = x
    menu[:y] = y
    menu[:context_menu_source] = :form
    menu[:form_field_key] = region[:key]
    popup[:form_context_menu] = menu
    @active_focus = :popup
    true
  end

  def handle_form_popup_context_menu_keyboard
    return false unless active_form_popup?

    popup = @popup.active_popup
    regions = popup[:mouse_form_field_regions] || []
    region = regions.find { |item| item[:key] == popup[:form_focus] }
    region ||= regions.first
    return false unless region

    handle_form_popup_context_menu(
      region[:x] + [region[:width] / 2, 0].max, region[:y], preserve_cursor: true
    )
  end

  def handle_form_context_menu_mouse_click(x, y)
    popup = @popup.active_popup
    menu = popup && popup[:form_context_menu]
    return false unless menu

    items = menu[:items] || []
    x0 = menu[:x].to_i
    y0 = menu[:y].to_i
    width = items.map { |item| item.to_s.length }.max.to_i + 4
    index = y - y0 - 1

    if x >= x0 && x < x0 + width - 1 &&
       index >= 0 && index < items.length && items[index] != :separator
      action = menu[:actions][index]
      menu[:selected_index] = index
      perform_form_context_menu_action(action) unless
        (menu[:disabled_actions] || []).include?(action)
    end

    restore_form_popup_after_context_menu
  end

  def perform_form_context_menu_action(action)
    popup = @popup.active_popup
    menu = popup && popup[:form_context_menu]
    return false unless menu

    field = (popup[:fields] || {})[menu[:form_field_key]]
    return false unless field

    ranges = field.selection_ranges
    selected_text = ranges.sort_by(&:first).map do |start_index, end_index|
      field.text[start_index...end_index].to_s
    end.join

    case action
    when :cut
      return false if ranges.empty?

      ClipboardManager.copy(selected_text, field.direction)
      field.delete_selection
    when :copy
      return false if ranges.empty?

      ClipboardManager.copy(selected_text, field.direction)
    when :paste
      pasted_text = ClipboardManager.paste.to_s
      field.paste_text(pasted_text) unless pasted_text.empty?
    end
    true
  end

  def restore_form_popup_after_context_menu
    popup = @popup.active_popup
    return false unless popup && popup[:form_context_menu]

    popup.delete(:form_context_menu)
    @active_focus = :popup
    @last_focus = :popup
    true
  end

  def handle_form_popup_checkbox_mouse_click(x, y)
    return false unless active_form_popup?

    popup = @popup.active_popup
    region = (popup[:mouse_checkbox_regions] || []).find do |item|
      x >= item[:x] && x < item[:x] + item[:width] &&
        y >= item[:y] && y < item[:y] + item[:height]
    end
    return false unless region

    fields = popup[:fields] || {}
    checkbox = fields[region[:key]]
    return false unless checkbox && checkbox.respond_to?(:toggle)

    popup[:form_focus] = region[:key]
    focus_form_fields(fields, region[:key])
    checkbox.toggle
    true
  end

  def handle_form_popup_input_mouse_click(x, y, shift: false)
    return false unless active_form_popup?

    popup = @popup.active_popup
    region = (popup[:mouse_form_field_regions] || []).find do |item|
      x >= item[:x] && x < item[:x] + item[:width] &&
        y >= item[:y] && y < item[:y] + item[:height]
    end
    return false unless region

    fields = popup[:fields] || {}
    field = fields[region[:key]]
    return false unless field

    popup[:form_focus] = region[:key]
    focus_form_fields(fields, region[:key])
    alignment = field.text.to_s.empty? || field.direction.to_s != 'rtl' ? :left : :right
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    previous_click = popup[:last_mouse_form_click]

    is_double_click =
      previous_click &&
      previous_click[:key] == region[:key] &&
      previous_click[:y] == y &&
      (x - previous_click[:x]).abs <= 1 &&
      (now - previous_click[:time]) <= 0.35

    if !shift && is_double_click && field.respond_to?(:select_word_at_visual_column) &&
       field.select_word_at_visual_column(
         x - region[:x], region[:width], alignment: alignment
       )
      popup[:last_mouse_form_click] = nil
      popup[:mouse_form_selection_key] = region[:key]
      popup[:mouse_form_word_selection] = {
        key: region[:key], origin_x: x, direction_set: false
      }
      return true
    end

    popup[:last_mouse_form_click] = {
      key: region[:key], x: x, y: y, time: now
    }
    field.place_cursor_at_visual_column(
      x - region[:x], region[:width], alignment: alignment,
      selecting: shift ? true : :begin
    )
    popup[:mouse_form_selection_key] = region[:key]
    true
  end

  def handle_form_popup_input_mouse_drag(x, y)
    return false unless active_form_popup?

    popup = @popup.active_popup
    field_key = popup[:mouse_form_selection_key]
    return false unless field_key

    region = (popup[:mouse_form_field_regions] || []).find do |item|
      item[:key] == field_key
    end
    return false unless region

    field = (popup[:fields] || {})[field_key]
    return false unless field

    word_selection = popup[:mouse_form_word_selection]
    if word_selection && word_selection[:key] == field_key && !word_selection[:direction_set]
      if x.to_i < word_selection[:origin_x].to_i
        field.reverse_visual_selection_anchor!
      end
      word_selection[:direction_set] = true
    end

    click_x = [[x.to_i, region[:x]].max, region[:x] + region[:width] - 1].min
    alignment = field.text.to_s.empty? || field.direction.to_s != 'rtl' ? :left : :right
    field.place_cursor_at_visual_column(
      click_x - region[:x], region[:width], alignment: alignment, selecting: true
    )
    true
  end

  def end_form_popup_input_mouse_selection
    return false unless active_form_popup?

    popup = @popup.active_popup
    was_selecting = !popup[:mouse_form_selection_key].nil?
    popup[:mouse_form_selection_key] = nil
    popup.delete(:mouse_form_word_selection)
    was_selecting
  end

  def active_form_popup?
    @popup&.active_popup && @popup.active_popup[:type] == :form
  end

  def focus_form_fields(fields, current_key)
    fields.each { |k, field| field.is_focused = (k == current_key) }
  end

  def normalize_form_modifiers(modifiers)
    mods = Array(modifiers).map { |m| m.to_s.downcase }
    {
      alt: mods.include?('alt') || mods.include?('meta') || mods.include?('option'),
      ctrl: mods.include?('ctrl') || mods.include?('control'),
      shift: mods.include?('shift')
    }
  end

  def alt_enter_key?(key_down, mods)
    mods[:alt] && %w[enter \r \n].include?(key_down)
  end

  def handle_form_primary_key(key, key_down, mods, popup, fields, field_keys, current_key)
    ctrl_n = (key_down == 'n' && mods[:ctrl]) || key_down.match?(/\A(?:ctrl|control)[+_ -]?n\z/)
    ctrl_p = (key_down == 'p' && mods[:ctrl]) || key_down.match?(/\A(?:ctrl|control)[+_ -]?p\z/)

    case key_down
    when 'tab'
      return :continue if @active_focus == :tree

      cycle_form_field(popup, fields, field_keys, current_key, mods[:shift] ? -1 : 1)
      true
    when 'n', 'ctrl+n', 'control+n', 'ctrl_n', 'control_n'
      return :continue unless ctrl_n
      return if @active_focus == :tree

      cycle_form_field(popup, fields, field_keys, current_key, 1)
      true
    when 'back_tab', 'backtab', "\e[z"
      return :continue if @active_focus == :tree

      cycle_form_field(popup, fields, field_keys, current_key, -1)
      true
    when 'p', 'ctrl+p', 'control+p', 'ctrl_p', 'control_p'
      return :continue unless ctrl_p
      return if @active_focus == :tree

      cycle_form_field(popup, fields, field_keys, current_key, -1)
      true
    when 'enter', "\r", "\n"
      if current_key == :cloudflare_info
        closing_tooltip = popup[:cloudflare_tooltip_visible]
        popup[:cloudflare_tooltip_visible] = !closing_tooltip
        @active_focus = :popup
        return true
      end
      @popup.submit(fields.transform_values(&:get_text)) if @popup.respond_to?(:submit)
      if !@popup.active? && @verb_table_view_active == true
        @active_focus = :table
        @last_focus = :table
      end
      true
    when 'esc', "\e", 'escape'
      if popup[:cloudflare_tooltip_visible]
        popup[:cloudflare_tooltip_visible] = false
        true
      else
        :continue
      end
    else
      :continue
    end
  end

  def cycle_form_field(popup, fields, field_keys, current_key, direction)
    return true unless field_keys.any?

    current_index = field_keys.index(current_key) || 0
    new_index = (current_index + direction) % field_keys.length
    popup[:form_focus] = field_keys[new_index]
    popup[:cloudflare_tooltip_visible] = false unless popup[:form_focus] == :cloudflare_info
    new_field = fields[popup[:form_focus]]
    new_field.cursor_index = new_field.text.length if new_field
    true
  end

  def form_system_or_navigation_key?(key_down)
    %w[up down page_up page_down left right home end backspace delete].include?(key_down) ||
      key_down.start_with?('alt_', 'ctrl_', 'super_', 'meta_')
  end

  def handle_form_system_key(key, modifiers, key_down, popup, fields, field_keys, current_key, current_field)
    return true unless current_field

    result = current_field.handle_key(key, modifiers)
    if result == :next_field && field_keys.any?
      return if @active_focus == :tree

      cycle_form_field(popup, fields, field_keys, current_key, 1)
    elsif result == :prev_field && field_keys.any?
      return if @active_focus == :tree

      cycle_form_field(popup, fields, field_keys, current_key, -1)
    end
    true
  end

  def inject_form_text(current_field, key, modifiers)
    return false unless current_field

    current_field.handle_key(key, modifiers)
    true
  end

  def close_help_popup
    # Gebruik hier jouw bestaande sluitlogica indien die anders heet.
    @popup.close if defined?(@popup) && @popup && @popup.respond_to?(:close)

    previous_focus = @focus_before_help || :tree

    @active_focus = previous_focus

    if (@active_focus == :command_mode) && defined?(@statusbar_field) && @statusbar_field
      @statusbar_field.is_focused = true
    end

    @last_focus = @active_focus
  end

  def restore_focus_after_help
    # Capture the historical path origins securely
    menu_origin = defined?(@menu_origin_focus) ? @menu_origin_focus : nil
    base_before = @focus_before_help || :tree

    @active_focus = if base_before == :menu || @active_focus == :menu
                      # MENU ROUTE DETECTIE: Grijp de diepere herkomst van het actieve paneel
                      menu_origin || (defined?(@last_focus) && @last_focus != :popup ? @last_focus : :tree)
                    else
                      # 💤 Standaard route fallback
                      base_before
                    end

    # Clean up fantoom references to keep memory states uncorrupted
    @menu_origin_focus = nil if defined?(@menu_origin_focus)
    @focus_before_help = nil if defined?(@focus_before_help)

    if (@active_focus == :command_mode) && defined?(@statusbar_field) && @statusbar_field
      @statusbar_field.is_focused = true
    end

    @last_focus = @active_focus
  end

  def configure_context_menu_submenu(popup, action)
    if popup[:context_menu_source] == :table
      settings = AppConfig.settings

      case action
      when :sort_submenu
        # Determine the menu type from the live view as well as the popup
        # marker. The marker can be absent on a context-menu instance created
        # before the verb-table-specific menu items are assigned.
        # The verb-table menu has a direct :study action (the deck menu uses
        # :study_submenu). Use that menu signature as a reliable fallback:
        # mouse events can arrive after the live view flag has changed.
        verb_table_context = popup[:verb_table_context] == true ||
                             @verb_table_view_active == true ||
                             Array(popup[:actions]).include?(:study)
        if verb_table_context
          table = @library&.selected_verb_table
          template = VerbLanguageTemplates.fetch(table&.language)
          return false unless table && template

          # Build the submenu only from the active language's verb-table
          # definition, in the same left-to-right order as its columns.
          columns = [
            [settings.language_string(:table_header_field1), 'form:study'],
            [template[:infinitive_label], 'form:infinitive']
          ]
          template[:fields].each do |field|
            columns << [field[:label], "form:#{field[:key]}"]
          end
          columns << [settings.language_string(:table_placeholder_meaning), 'form:meaning']
          popup[:verb_table_context] = true
          popup[:submenu_rtl] = table.language.to_s == 'he'
          popup[:submenu_items] = columns.map(&:first)
          popup[:submenu_actions] = columns.map(&:last)
        else
          popup[:submenu_rtl] = false
          popup[:submenu_items] = [
            settings.language_string(:table_header_field1),
            settings.language_string(:table_header_field2),
            settings.language_string(:table_header_field3),
            settings.language_string(:table_header_field4)
          ]
          popup[:submenu_actions] = %w[1 2 3 4]
        end

      when :study_submenu
        verb_table_context = popup[:verb_table_context] == true ||
                             @verb_table_view_active == true
        if verb_table_context
          popup[:submenu_items] = [
            settings.language_string(:study_verb_drill_title),
            settings.language_string(:study_spot_differences_title)
          ]
          popup[:submenu_actions] = %w[1 2]
        else
          popup[:submenu_items] = [
            settings.language_string(:study_drill_title),
            settings.language_string(:study_quiz_title),
            settings.language_string(:study_multiple_choice_title),
            settings.language_string(:study_play_memory_title),
            settings.language_string(:study_play_two_of_a_kind_title)
          ]
          popup[:submenu_actions] = %w[1 2 3 4 5]
        end
      end
    elsif action == :study_submenu
      popup[:submenu_items] = popup[:submenu_options] || []
      popup[:submenu_actions] = popup[:submenu_actions] || []
    else
      return false
    end

    popup[:submenu_selected_index] = 0
    # Keep keyboard focus in the newly opened submenu. Without this flag,
    # Up/Down treat the submenu as inactive and move the parent-menu cursor.
    popup[:submenu_hovered] = true
    true
  end

  def move_context_menu_selection(direction)
    active_popup = @popup.active_popup
    popup = active_popup[:form_context_menu] || active_popup
    items = popup[:items] || []
    return if items.empty?

    actions = popup[:actions] || []
    disabled_actions = popup[:disabled_actions] || []

    current = popup[:selected_index].to_i

    items.length.times do
      current = (current + direction) % items.length

      next if items[current] == :separator
      next if disabled_actions.include?(actions[current])

      popup[:selected_index] = current
      return
    end
  end
end
