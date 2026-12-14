module TableMouseHandler
  def show_verb_table_selector_popup(x, y)
    tables = Array(@library&.verb_tables)
    labels = tables.map { |table| table.language.to_s.strip.upcase }
    labels << '+'

    current_table = @library&.selected_verb_table

    @popup.show(title: '', type: :context_menu, alignment: :left) { true }
    popup = @popup.active_popup
    popup[:items] = labels
    popup[:actions] = Array.new(tables.length, :verb_table_template_select)
    popup[:verb_table_languages] = Array.new(tables.length) + [nil]
    popup[:verb_table_table_ids] = tables.map(&:id) + [nil]
    popup[:context_menu_source] = :verb_table_selector
    popup[:disabled_actions] = []
    popup[:submenu_items] = []
    popup[:submenu_options] = []
    popup[:submenu_actions] = []
    popup[:selected_index] = tables.index { |table| table.id == current_table&.id } || 0
    popup[:x] = x
    # Open below the title bar so the menu border does not cover the panel title.
    popup[:y] = y + 1
    @active_focus = :popup
    true
  end

  def select_verb_table_by_id(table_id)
    return false unless @library&.select_verb_table(table_id)

    @table_state.select(0) if @table_state
    @table_viewport_offset = 0
    @normal_page_viewport_start = 0
    @active_focus = :table
    @last_focus = :table
    invalidate_verb_table_presentation_caches
    true
  end

  def show_custom_verb_table_popup(table: nil)
    # The form may be opened from the language selector in the menu bar.
    # Always return focus to the verb table when the form is closed.
    @last_focus = :table

    language_placeholder = AppConfig.settings.language_string(:custom_verb_table_language_placeholder)
    columns_placeholder = AppConfig.settings.language_string(:custom_verb_table_columns_placeholder)
    template = table && VerbLanguageTemplates.fetch(table.language)
    default_columns = if table&.custom
                        table.form_columns
                      else
                        Array(template && template[:fields]).map { |field| field[:label] }
                      end

    fields = {}
    readonly_fields = []
    if table.nil? || table.custom
      language_field = RatinField.new(placeholder: language_placeholder)
      language_field.text = table&.language.to_s
      columns_field = RatinField.new(placeholder: columns_placeholder)
      columns_field.text = default_columns.join(', ')
      fields[:language] = language_field
      fields[:columns] = columns_field
    else
      readonly_fields = [
        { label: language_placeholder, value: table.language },
        { label: columns_placeholder, value: default_columns.join(', ') }
      ]
    end

    if table
      delete_field = RatinField.new(placeholder: AppConfig.settings.language_string(:custom_verb_table_delete_placeholder))
      fields[:remove] = delete_field
    end

    @popup.show(title: AppConfig.settings.language_string(table ? :custom_verb_table_edit_title : :custom_verb_table_new_title),
                type: :form, fields: fields, readonly_fields: readonly_fields) do |data|
      if table && data[:remove].to_s.strip.casecmp('DELETE').zero?
        @awaiting_custom_verb_table_delete_confirmation = table.id
        @active_focus = :command_mode
        @last_focus = :table
        @command_mode_visible = true
        prompt = AppConfig.settings.language_string(:custom_verb_table_delete_confirm_message)
        trigger_statusbar_message("#{prompt} (y/n)", type: :warning, expires: false)
        next true
      end

      if table
        if table.custom
          language = data[:language].to_s.strip.downcase
          columns = VerbTable.normalize_form_columns(data[:columns].to_s.split(','))
          raise ArgumentError, AppConfig.settings.language_string(:custom_verb_table_required_error) if language.empty? || columns.empty?
          raise ArgumentError, AppConfig.settings.language_string(:custom_verb_table_standard_language_error) if VerbLanguageTemplates.supported?(language)
          @library.verb_tables_for_language(language).each do |existing|
            next if existing.id == table.id
            raise ArgumentError, AppConfig.settings.language_string(:custom_verb_table_duplicate_language_error)
          end
          table.language = language
          table.name = nil
          table.form_columns = columns
        end
        # Imported tables expose their template language and columns as
        # read-only information. Their structure is never changed here.
      else
        language = data[:language].to_s.strip.downcase
        columns = VerbTable.normalize_form_columns(data[:columns].to_s.split(','))
        raise ArgumentError, AppConfig.settings.language_string(:custom_verb_table_required_error) if language.empty? || columns.empty?
        if VerbLanguageTemplates.supported?(language)
          raise ArgumentError, AppConfig.settings.language_string(:custom_verb_table_standard_language_error)
        end
        created = @library.create_verb_table(language: language, custom: true, form_columns: columns,
                                              select: true)
        @library.select_verb_table(created.id)
      end
      @library_dirty = true
      invalidate_verb_table_presentation_caches
      @table_state.select(0) if @table_state
      @table_viewport_offset = 0
      @normal_page_viewport_start = 0
      @active_focus = :table
      @last_focus = :table
      @menu_dropdown_open = false if defined?(@menu_dropdown_open)
      @menu_submenu_pinned = false if defined?(@menu_submenu_pinned)
      @menu_origin_focus = nil if defined?(@menu_origin_focus)
      @focus_before_help = nil if defined?(@focus_before_help)
      @active_submenu_idx = 0 if defined?(@active_submenu_idx)
      true
    rescue ArgumentError => error
      trigger_statusbar_message(error.message, type: :warning) if respond_to?(:trigger_statusbar_message)
      false
    end
    if table && @popup.active_popup
      @popup.active_popup[:return_to_verb_table] = true
    end
    @active_focus = :popup
    true
  end

  def selected_library_deck
    @library&.subjects&.[](@current_subject_idx || 0)
            &.sources&.[](@current_source_idx || 0)
            &.decks&.[](@current_deck_idx || 0)
  end

  def show_deck_settings_popup(deck: selected_library_deck)
    return false unless deck

    @last_focus = :table
    language_field = RatinField.new(
      placeholder: 'Language code of the terms (e.g. en, nl, de)'
    )
    language_field.text = deck.language_code.to_s

    fields = {
      language_code: language_field,
      auto_fill_context: RatinCheckbox.new(
        label: 'Automatically fill context on Enter',
        checked: deck.auto_fill_context == true
      )
    }

    @popup.show(title: 'Edit deck', type: :form, fields: fields) do |data|
      language_code = data[:language_code].to_s.strip.downcase
      begin
        deck.language_code = ISO6391.normalize(language_code)
      rescue ArgumentError
        @active_focus = :popup
        trigger_statusbar_message(
          'Enter a valid two-letter ISO 639-1 language code for the terms.',
          type: :warning
        )
        next false
      end

      deck.auto_fill_context = popup_case_sensitive_value(data[:auto_fill_context])
      @library_dirty = true
      @active_focus = :table
      @last_focus = :table
      true
    end
    @popup.active_popup[:form_spacer_before] = [:auto_fill_context] if @popup.active_popup
    @active_focus = :popup
    true
  end

  def apply_selected_verb_table_language(language)
    if language.nil?
      return show_custom_verb_table_popup
    end
    normalized_language = language.to_s.strip.downcase

    unless VerbLanguageTemplates.supported?(normalized_language)
      @active_focus = :table
      trigger_statusbar_message(
        AppConfig.settings.language_string(:verb_table_language_error),
        type: :warning
      ) if respond_to?(:trigger_statusbar_message)
      @last_focus = :table
      return false
    end

    # Each language has its own verb table. Reuse an existing table for the
    # selected language rather than changing the language of the current table.
    current_table = @library&.selected_verb_table
    table = if current_table&.language.to_s.strip.downcase == normalized_language
              current_table
            else
              Array(@library&.verb_tables_for_language(normalized_language)).first
            end

    if table
      if current_table&.id != table.id
        @library.select_verb_table(table.id)
      end
      @table_state.select(0) if @table_state
      @table_viewport_offset = 0
      @normal_page_viewport_start = 0
      @active_focus = :table
      @last_focus = :table
      invalidate_verb_table_presentation_caches
      return true
    end

    # No table exists for this language yet: create a separate one and leave
    # all tables in other languages untouched.
    show_new_verb_table_popup(language: normalized_language)
  end

  def invalidate_verb_table_presentation_caches
    @table_visual_layout_cache = {}
    @table_visual_cache = {}
    @table_search_regex_signature = nil
    @table_search_regex_cache = nil
    @active_cards_cache_node = nil
    @active_cards_cache_cards = nil
  end

  def show_new_verb_table_popup(language: nil)
    normalized_language = language.to_s.strip.downcase
    return false unless VerbLanguageTemplates.supported?(normalized_language)

    table = @library.verb_tables_for_language(normalized_language).first
    created = table.nil?
    table ||= @library.create_verb_table(language: normalized_language)
    @library.select_verb_table(table.id)
    AppConfig.settings.last_selected_verb_table_id = table.id
    AppConfig.settings.save
    @library_dirty = true if created

    @table_state.select(0) if @table_state
    @table_viewport_offset = 0
    @normal_page_viewport_start = 0
    @active_focus = :table
    @last_focus = :table
    invalidate_verb_table_presentation_caches
    true
  end

  def handle_mouse_table_click(x, y, modifiers = [])
    focus_before_switch = @active_focus
    return false if @active_focus == :study_focus_mode

    close_tree_context_menu_for_panel_click(:table)

    deck_settings_region = @deck_settings_mouse_region
    if !@verb_table_view_active && deck_settings_region &&
       x >= deck_settings_region[:x] && x < deck_settings_region[:x] + deck_settings_region[:width] &&
       y >= deck_settings_region[:y] && y < deck_settings_region[:y] + deck_settings_region[:height]
      close_command_mode_for_mouse(:table)
      show_deck_settings_popup
      return true
    end

    settings_region = @verb_table_settings_mouse_region
    if @verb_table_view_active && settings_region &&
       x >= settings_region[:x] && x < settings_region[:x] + settings_region[:width] &&
       y >= settings_region[:y] && y < settings_region[:y] + settings_region[:height]
      close_command_mode_for_mouse(:table)
      show_custom_verb_table_popup(table: @library&.selected_verb_table)
      return true
    end

    close_region = @verb_table_close_mouse_region
    if @verb_table_view_active && close_region &&
       x >= close_region[:x] && x < close_region[:x] + close_region[:width] &&
       y >= close_region[:y] && y < close_region[:y] + close_region[:height]
      close_command_mode_for_mouse(:tree)
      activate_tree_table_panel(:tree)
      return true
    end

    return false if !@verb_table_view_active && %i[subject source].include?(@selected_tree_type)

    header = @table_header_mouse_region

    if header &&
       x >= header[:x] &&
       x < header[:x] + header[:width] &&
       y >= header[:y] &&
       y < header[:y] + header[:height]

      # Als Table nog niet actief was: alleen focus activeren.
      unless @active_focus == :table
        @selected_tree_paths = []
        reset_tree_shift_selection if respond_to?(:reset_tree_shift_selection)
        close_command_mode_for_mouse(:table)
        @active_focus = :table
        @last_focus = :table
        return true
      end

      widths = @table_column_widths
      return true unless widths

      relative_x = x - header[:x]

      if @verb_table_view_active
        study_width = widths[:checkbox] + 3
        if relative_x < study_width
          sort_key = '1'
        else
          table = @library&.selected_verb_table
          template = table && VerbLanguageTemplates.fetch(table.language)
          definitions = if table&.custom
                          table.form_columns.each_index.map { |index| { key: "custom_#{index}" } }
                        else
                          template ? template[:fields] : []
                        end
          cursor = study_width
          sort_key = '4'
          widths[:content_columns].each_with_index do |column_width, column_index|
            cursor += widths[:divider]
            if relative_x < cursor + column_width
              sort_key = if column_index.zero?
                           '2'
                         elsif column_index == widths[:content_columns].length - 1
                           '4'
                         else
                           "form:#{definitions[column_index - 1][:key]}"
                         end
              break
            end
            cursor += column_width
          end
        end
      else
        study_width = widths[:checkbox] + (@show_table_dividers == true ? 2 : 3)
        term_width = widths[:term] + 3
        context_width = widths[:context] + 3
        sort_key = if relative_x < study_width
                     '1'
                   elsif relative_x < study_width + term_width
                     '2'
                   elsif relative_x < study_width + term_width + context_width
                     '3'
                   else
                     '4'
                   end
      end

      handle_table_sorting(sort_key)
      return true
    end

    panel_region = @table_panel_mouse_region

    if panel_region &&
       x >= panel_region[:x] &&
       x < panel_region[:x] + panel_region[:width] &&
       y >= panel_region[:y] &&
       y < panel_region[:y] + panel_region[:height]

      rows_region = @table_rows_mouse_region

      inside_rows =
        rows_region &&
        x >= rows_region[:x] &&
        x < rows_region[:x] + rows_region[:width] &&
        y >= rows_region[:y] &&
        y < rows_region[:y] + rows_region[:height]

      unless inside_rows
        @selected_tree_paths = []
        reset_tree_shift_selection if respond_to?(:reset_tree_shift_selection)
        close_command_mode_for_mouse(:table)
        @active_focus = :table
        @last_focus = :table
        return true
      end
    end

    mods = Array(modifiers).map { |modifier| modifier.to_s.downcase }
    has_ctrl = mods.include?('ctrl') || mods.include?('control')
    has_shift = mods.include?('shift')
    @table_single_drag_pending = false if has_ctrl || has_shift

    region = @table_rows_mouse_region
    return false unless region
    return false unless @table_state

    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    has_search_matches = @search_matches && @search_matches.any?
    viewport_start = current_table_viewport_offset(has_search_matches).to_i
    index = y - region[:y] + viewport_start

    cards = active_cards_for_table

    unless cards && index >= 0 && index < cards.length
      @selected_tree_paths = []
      reset_tree_shift_selection if respond_to?(:reset_tree_shift_selection)
      close_command_mode_for_mouse(:table)
      @active_focus = :table
      @last_focus = :table

      return true
    end

    # In the verb table, the first column is the persistent Study checkbox.
    if @verb_table_view_active && @table_column_widths
      study_column_end = region[:x] + @table_column_widths[:checkbox].to_i + 3
      if x < study_column_end
        verb = cards[index]
        if verb
          verb.study = !verb.study
          @library_dirty = true
          @table_state.select(index)
          @active_focus = :table
          @last_focus = :table
          return true
        end
      end
    end

    # Tijdens Table Search/Replace zijn alleen gevonden rijen aanklikbaar.
    table_search_active = @search_matches && @search_matches.any? &&
                          (@active_focus == :table ||
                           (@active_focus == :replace_mode && @last_focus == :table))
    return true if table_search_active && !@search_matches.include?(index)

    @selected_table_rows ||= []

    if has_shift
      @table_drag_selecting = false
      @table_drag_anchor = nil
      @table_drag_last_index = nil
      unless @table_shift_selection_active && !@selection_anchor.nil?
        @selection_anchor = @table_state.selected || index
        @table_shift_selection_active = true
      end

      update_table_range_selection(@selection_anchor, index)
    elsif has_ctrl
      @table_drag_selecting = false
      @table_drag_anchor = nil
      @table_drag_last_index = nil
      @table_shift_selection_active = false
      toggle_mark(index)
      @selection_anchor = index
    else
      selected_rows = @selected_table_rows || []

      if selected_rows.include?(index)
        # Klik op bestaande selectie: selectie behouden,
        # verplaatsmodus voorbereiden.
        @table_drag_selecting = false
        @table_drag_anchor = nil
        @table_drag_last_index = nil
        @table_move_dragging = true
        @table_move_drag_start_index = index
      else
        # Klik op niet-geselecteerde kaart: nieuwe selectie.
        clear_table_range_selection
        @selection_anchor = index
        @table_shift_selection_active = false
        @table_drag_selecting = true
        @table_drag_anchor = index
        @table_drag_last_index = index
        @table_move_dragging = false
        @table_move_drag_start_index = nil
        @table_single_drag_pending = true
      end
    end

    @table_state.select(index)

    @selected_tree_paths = []
    reset_tree_shift_selection if respond_to?(:reset_tree_shift_selection)
    close_command_mode_for_mouse(:table)
    @active_focus = :table
    @last_focus = :table

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    previous_click = @table_last_click

    is_double_click =
      !has_ctrl && !has_shift &&
      previous_click &&
      previous_click[:index] == index &&
      (now - previous_click[:time]) <= 0.35

    if is_double_click
      @table_last_click = nil

      # The form popup captures the following mouse-up event, so the normal
      # table mouse-up cleanup will not run after this double-click.
      # Clear the pending drag state before opening the card editor; otherwise
      # the first Escape only cancels that stale drag instead of closing it.
      @table_drag_selecting = false
      @table_single_drag_pending = false
      @table_drag_anchor = nil
      @table_drag_last_index = nil
      @table_move_dragging = false
      @table_move_drag_start_index = nil
      @table_move_drop_target_path = nil
      @table_move_drag_x = nil
      @table_move_drag_y = nil

      handle_table_mutation('enter', [], :table, index)
    else
      @table_last_click = {
        index: index,
        time: now
      }
    end

    true
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end

  def handle_mouse_table_drag(x, y)
    return false unless @table_drag_selecting
    return false unless @table_state

    @table_drag_x = x
    @table_drag_y = y

    region = @table_rows_mouse_region
    return false unless region

    top_y = region[:y]
    bottom_y = region[:y] + region[:height] - 1
    y = [[y, top_y].max, bottom_y].min

    cards = active_cards_for_table
    return false if cards.nil? || cards.empty?

    viewport_start = current_table_viewport_offset(
      @search_matches && @search_matches.any?
    ).to_i

    index = y - region[:y] + viewport_start
    index = [[index, 0].max, cards.length - 1].min

    return false if index == @table_drag_last_index

    @table_single_drag_pending = false if index != @table_drag_anchor

    update_table_range_selection(@selection_anchor, index)
    @table_state.select(index)
    @current_card_idx = index
    @table_drag_last_index = index

    true
  end

  def handle_mouse_table_move_drag(x, y)
    focus_before_switch = @active_focus
    return false unless @table_move_dragging

    @table_move_drag_x = x
    @table_move_drag_y = y

    @mouse_x = x
    @mouse_y = y
    @mouse_hover_active = true

    true
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end

  def check_table_mouse_drag_autoscroll
    return unless @table_drag_selecting
    return unless @table_state

    region = @table_rows_mouse_region
    return unless region

    x = @table_drag_x
    y = @table_drag_y
    return if x.nil? || y.nil?

    direction =
      if y <= region[:y]
        :up
      elsif y >= region[:y] + region[:height] - 1
        :down
      end

    return unless direction

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return if @table_drag_autoscroll_at &&
              now - @table_drag_autoscroll_at < 0.1

    scroll_x = [[x, region[:x]].max,
                region[:x] + region[:width] - 1].min

    scroll_y =
      if direction == :up
        region[:y]
      else
        region[:y] + region[:height] - 1
      end

    return unless handle_mouse_table_scroll(
      scroll_x, scroll_y, direction
    )

    @table_drag_autoscroll_at = now
    handle_mouse_table_drag(x, y)
  end

  def handle_mouse_table_scroll(x, y, direction)
    return false if @active_focus == :study_focus_mode

    region = @table_rows_mouse_region
    return false unless region
    return false unless @table_state

    # Alleen scrollen binnen het gegevensgedeelte van de Table.
    return false unless x >= region[:x] &&
                        x < region[:x] + region[:width] &&
                        y >= region[:y] &&
                        y < region[:y] + region[:height]

    cards = active_cards_for_table
    return false if cards.nil? || cards.empty?

    has_search = @search_matches && @search_matches.any?
    total_rows = cards.length
    visible_height = [(@table_visible_height || 1).to_i, 1].max
    max_offset = [total_rows - visible_height, 0].max

    current = current_table_viewport_offset(has_search)
    new_offset = if direction == :up
                   [current - 1, 0].max
                 else
                   [current + 1, max_offset].min
                 end

    set_table_viewport_offset(new_offset)

    @table_mouse_scroll_active = true

    # Houd de juiste viewportvariabele bij.
    if has_search
      @search_page_viewport_start = new_offset
    else
      @normal_page_viewport_start = new_offset
    end

    true
  end

  def handle_mouse_hover(x, y)
    focus_before_switch = @active_focus
    return false if @popup&.active?

    @mouse_x = x
    @mouse_y = y

    if AppConfig.settings.mouse_focus_on_hover &&
       mouse_inside_region?(@bottom_mouse_region, x, y) &&
       @active_focus != :command_mode

      @active_focus = :command_mode
      @last_focus = :command_mode
      @command_mode_visible = true
      return true
    end

    return false if %i[menu startup_screen].include?(@active_focus)

    inside_table = mouse_inside_region?(@table_panel_mouse_region, x, y)
    inside_tree = mouse_inside_region?(@tree_mouse_region, x, y)
    @mouse_hover_active = inside_table || inside_tree

    return false unless AppConfig.settings.mouse_focus_on_hover

    if inside_table
      close_command_mode_for_mouse(:table)

      if @active_focus == :tree
        @selected_tree_paths = []
        reset_tree_shift_selection if respond_to?(:reset_tree_shift_selection)
      end

      return false if %i[subject source].include?(@selected_tree_type)

      cards = active_cards_for_table

      if cards && !cards.empty? && @table_state
        selected = @table_state.selected

        if selected.nil?
          @table_state.select(0)
        elsif selected.to_i < 0
          @table_state.select(0)
        elsif selected.to_i >= cards.length
          @table_state.select(cards.length - 1)
        end
      end

      close_command_mode_for_mouse(:table)

      @active_focus = :table
      @last_focus = :table
      return true
    elsif inside_tree
      @sort_indicator_visible = false if @active_focus == :table
      close_command_mode_for_mouse(:tree)

      if @active_focus == :table
        @selected_table_rows = []
        @selection_anchor = nil
        @table_shift_selection_active = false
      end

      @active_focus = :tree
      @last_focus = :tree
      return true
    end

    false
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end

  def move_selected_table_cards_to_deck(target_path)
    return 0 unless target_path.is_a?(Array) && target_path.length == 3

    selected_rows = Array(@selected_table_rows).uniq.sort
    return 0 if selected_rows.empty?

    source_cards = active_cards_for_table
    return 0 unless source_cards && !source_cards.empty?

    source_path = @tree&.selected_path
    return 0 unless source_path.is_a?(Array) && source_path.length == 3

    nodes = @tree&.visible_nodes || []

    source_node = nodes.find { |node| node[:path] == source_path }
    target_node = nodes.find { |node| node[:path] == target_path }

    return 0 unless source_node && source_node[:type] == :deck
    return 0 unless target_node && target_node[:type] == :deck

    source_deck = source_node[:object]
    target_deck = target_node[:object]

    return 0 unless source_deck && target_deck
    return 0 if source_deck.equal?(target_deck)

    selected_cards = selected_rows.filter_map do |row|
      source_cards[row] if row >= 0 && row < source_cards.length
    end

    return 0 if selected_cards.empty?

    # Eén snapshot voor de volledige verplaatsing.
    allow_snapshot!
    save_history_snapshot(
      target: { type: :tree, path: source_path.map(&:to_s) }
    )

    # Verwijder in omgekeerde indexvolgorde om indexverschuiving te voorkomen.
    selected_rows.reverse_each do |row|
      source_deck.cards.delete_at(row) if row >= 0 && row < source_deck.cards.length
    end

    # Voeg de kaarten in hun oorspronkelijke selectievolgorde toe.
    target_deck.cards ||= []
    target_deck.cards.concat(selected_cards)

    @library_dirty = true

    # Cache van actieve Table-kaarten invalidiseren.
    @active_cards_cache_node = nil
    @active_cards_cache_cards = nil

    # Selectie opruimen na verplaatsing.
    @selected_table_rows = []
    @selection_anchor = nil
    @table_shift_selection_active = false
    @table_state.select(0) if @table_state

    selected_cards.length
  end

  def mouse_inside_region?(region, x, y)
    return false unless region

    x >= region[:x] &&
      x < region[:x] + region[:width] &&
      y >= region[:y] &&
      y < region[:y] + region[:height]
  end

  def handle_mouse_table_context_menu(x, y)
    # Mouse-closing Help/About leaves focus on the menu bar while the
    # original panel remains in @last_focus. Restore that panel before the
    # context-menu transition so normal panel cleanup/dimming is preserved.
    if @active_focus == :menu && @menu_submenu_pinned
      restored_focus = @last_focus || @menu_origin_focus || :tree
      restored_focus = :tree if %i[menu popup command_mode].include?(restored_focus)
      @active_focus = restored_focus
    end

    focus_before_switch = @active_focus
    # Opening a panel context menu supersedes a pinned Help/About submenu.
    @menu_dropdown_open = false
    @menu_submenu_pinned = false
    @active_submenu_idx = 0
    if @popup&.active? && @popup.active_popup[:type] == :context_menu
      if @popup.active_popup[:context_menu_source] == :table
        # A table context menu can outlive a switch between the deck and
        # verb-table views. Reuse it only when its menu type still matches
        # the currently active table view.
        existing_verb_table_context = @popup.active_popup[:verb_table_context] == true
        current_verb_table_context = @verb_table_view_active == true
        return true if existing_verb_table_context == current_verb_table_context
      end

      # Replace a menu from the other panel or from the previous table view.
      @popup.close
    end

    region = @table_panel_mouse_region
    return false unless region
    return false unless @table_rows_mouse_region
    return false unless mouse_inside_region?(@table_panel_mouse_region, x, y)

    rows_region = @table_rows_mouse_region
    inside_rows =
      x >= rows_region[:x] &&
      x < rows_region[:x] + rows_region[:width] &&
      y >= rows_region[:y] &&
      y < rows_region[:y] + rows_region[:height]

    if inside_rows
      viewport_start = (@table_viewport_offset || 0).to_i
      index = y - rows_region[:y] + viewport_start
      cards = active_cards_for_table

      return false unless cards && index >= 0 && index < cards.length

      @context_menu_table_index = index

      # Match Tree behavior: set the context-menu target/cursor without
      # turning an unselected row into a bulk-selection.
      @table_state.select(index)
      @current_card_idx = index
    else
      # Contextmenu openen mag de bestaande bulkselectie niet wissen.
      @context_menu_table_index = nil
    end

    close_command_mode_for_mouse(:table)
    @active_focus = :table
    @last_focus = :table

    settings = AppConfig.settings

    @popup.show(title: '', type: :context_menu, alignment: :left) do |_form_data|
      true
    end

    verb_table_menu = @verb_table_view_active == true
    if verb_table_menu
      @popup.active_popup[:items] = [
        settings.language_string(:table_context_undo),
        settings.language_string(:table_context_redo),
        :separator,
        settings.language_string(:table_context_add),
        settings.language_string(:table_context_rename),
        settings.language_string(:table_context_delete),
        settings.language_string(:table_context_sort),
        :separator,
        settings.language_string(:table_context_search),
        settings.language_string(:table_context_replace),
        :separator,
        settings.language_string(:table_context_speak),
        :separator,
        settings.language_string(:study_verb_drill_title)
      ]
      @popup.active_popup[:actions] = [
        :undo, :redo, nil, :add, :edit, :delete,
        :sort_submenu, nil, :search, :replace, nil, :play, nil, :study
      ]
      @popup.active_popup[:verb_table_context] = true
    else
      @popup.active_popup[:items] = [
        settings.language_string(:table_context_undo),
        settings.language_string(:table_context_redo),
        :separator,
        settings.language_string(:table_context_add),
        settings.language_string(:table_context_rename),
        settings.language_string(:table_context_delete),
        settings.language_string(:table_context_sort),
        :separator,
        settings.language_string(:table_context_search),
        settings.language_string(:table_context_replace),
        :separator,
        settings.language_string(:table_context_speak),
        :separator,
        settings.language_string(:table_context_study)
      ]
      @popup.active_popup[:actions] = [
        :undo, :redo, nil, :add, :edit, :delete,
        :sort_submenu, nil, :search, :replace, nil, :play, nil, :study_submenu
      ]
    end

    @popup.active_popup[:context_menu_source] = :table
    # Store an explicit false as well, so deck menus can be distinguished
    # reliably from verb-table menus when a popup is reused.
    @popup.active_popup[:verb_table_context] = verb_table_menu

    @popup.active_popup[:disabled_actions] = []
    @popup.active_popup[:submenu_items] = []
    @popup.active_popup[:submenu_options] = []
    @popup.active_popup[:submenu_actions] = []
    @popup.active_popup[:selected_index] = 0
    @popup.active_popup[:submenu_selected_index] = 0
    @popup.active_popup[:submenu_hovered] = false
    @popup.active_popup[:x] = x
    @popup.active_popup[:y] = y

    @popup.active_popup[:disabled_actions] << :undo if @undo_stack.nil? || @undo_stack.empty?
    @popup.active_popup[:disabled_actions] << :redo if @redo_stack.nil? || @redo_stack.empty?
    if @context_menu_table_index.nil?
      @popup.active_popup[:disabled_actions].concat(%i[edit delete play])
    end

    @active_focus = :popup
    true
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end
end
