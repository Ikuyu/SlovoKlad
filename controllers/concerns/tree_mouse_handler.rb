module TreeMouseHandler
  def handle_mouse_tree_click(x, y, modifiers = [])
    focus_before_switch = @active_focus
    region = @tree_mouse_region

    # Een klik ergens binnen het Tree-paneel sluit een contextmenu uit de
    # Table en draagt de focus over naar de Tree, ook op de rand/titel.
    if region &&
       x >= region[:x] &&
       x < region[:x] + region[:width] &&
       y >= region[:y] &&
       y < region[:y] + region[:height] &&
       @popup&.active? &&
       @popup.active_popup[:type] == :context_menu &&
       @popup.active_popup[:context_menu_source] == :table
      @popup.close
      @active_focus = :tree
      @last_focus = :tree
    else
      close_tree_context_menu_for_panel_click(:tree)
    end

    mods = Array(modifiers).map { |modifier| modifier.to_s.downcase }
    has_ctrl = mods.include?('ctrl') || mods.include?('control')
    has_shift = mods.include?('shift')

    region = @tree_mouse_region
    return false unless region
    return false unless @tree && @tree_state

    # Klik op de bovenrand/titel activeert Tree zonder selectie te wijzigen.
    if x >= region[:x] &&
       x < region[:x] + region[:width] &&
       y == region[:y]

      if @active_focus == :table
        @selected_table_rows = []
        @selection_anchor = nil
        @table_shift_selection_active = false
      end

      close_command_mode_for_mouse(:tree)

      @sort_indicator_visible = false if @active_focus == :table
      @active_focus = :tree
      @last_focus = :tree

      return true
    end

    return false unless x >= region[:x] + 1 &&
                        x < region[:x] + region[:width] - 1

    return false unless y >= region[:y] + 1 &&
                        y < region[:y] + region[:height] - 1

    viewport_start = (@tree_mouse_viewport_start || 0).to_i
    was_mouse_scrolling = @tree_mouse_scroll_active
    index = y - (region[:y] + 1) + viewport_start

    nodes = @tree.visible_nodes
    unless nodes && index >= 0 && index < nodes.length
      if @active_focus == :table
        @selected_table_rows = []
        @selection_anchor = nil
        @table_shift_selection_active = false
      end

      close_command_mode_for_mouse(:tree)

      @sort_indicator_visible = false if @active_focus == :table
      @active_focus = :tree
      @last_focus = :tree
      @tree_state.select(@tree_state.selected || 0) unless nodes.nil? || nodes.empty?
      return true
    end

    node = nodes[index]
    path = node[:path]

    # Tijdens Tree Search/Replace zijn alleen gevonden regels aanklikbaar.
    tree_search_active = @tree_search_matches && @tree_search_matches.any? &&
                         (@active_focus == :tree ||
                          (@active_focus == :replace_mode && @last_focus == :tree))
    return true if tree_search_active && !@tree_search_matches.include?(path)

    existing_selection = Array(@selected_tree_paths).dup
    existing_selection = [@tree.selected_path] if existing_selection.empty?

    tree_move_was_selected = existing_selection.include?(path)

    @selected_tree_type = node[:type]
    @selected_tree_paths ||= []

    @tree_move_dragging =
      !has_ctrl && !has_shift && existing_selection.include?(path)

    if @tree_move_dragging
      # Bestaande selectie behouden tijdens het voorbereiden van verplaatsen.
      @tree_drag_selecting = false
      @tree_drag_anchor = nil
      @tree_drag_last_index = nil
    elsif has_shift
      unless @tree_shift_selection_active && !@tree_selection_anchor.nil?
        @tree_selection_anchor = @tree_state.selected || index
        begin_tree_shift_selection(@tree_selection_anchor)
      end

      update_tree_range_selection(nodes, @tree_selection_anchor, index)
    elsif has_ctrl
      reset_tree_shift_selection

      if @selected_tree_paths.include?(path)
        @selected_tree_paths.delete(path)
      else
        @selected_tree_paths << path
      end
    else
      unless tree_move_was_selected
        @selected_tree_paths = []
        @tree_drag_last_index = nil
        reset_tree_shift_selection
      end
    end

    @tree_move_dragging = !has_ctrl && !has_shift && tree_move_was_selected
    @tree_move_drag_start_path = @tree_move_dragging ? path.dup : nil

    @tree_drag_selecting = !has_ctrl && !has_shift && !@tree_move_dragging
    @tree_drag_anchor = index if @tree_drag_selecting
    @tree_drag_last_index = index if @tree_drag_selecting
    begin_tree_shift_selection(index) if @tree_drag_selecting

    @tree_state.select(index)
    @tree.selected_path = path

    if was_mouse_scrolling
      @tree_page_viewport_start = viewport_start
      @tree_page_navigation_active = true
      @tree_viewport_render_lock = viewport_start
    end

    if @active_focus == :table
      @selected_table_rows = []
      @selection_anchor = nil
      @table_shift_selection_active = false
    end

    close_command_mode_for_mouse(:tree)

    @sort_indicator_visible = false if @active_focus == :table
    @active_focus = :tree
    @last_focus = :tree

    sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)

    # The first click from the menu bar or command mode only transfers
    # focus to the Tree. Do not also expand/collapse the clicked node.
    if %i[menu command_mode table].include?(focus_before_switch)
      @tree_last_click_index = nil
      @tree_last_click_time = nil
      @tree_click_pending_path = nil
      return true
    end

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    repeated_click = !has_ctrl && !has_shift &&
                     @tree_last_click_index == index &&
                     @tree_last_click_time &&
                     now - @tree_last_click_time < 0.35

    @tree_last_click_index = repeated_click ? nil : index
    @tree_last_click_time = repeated_click ? nil : now

    # Defer folder expansion until mouse-up so a long press can rename
    # the item without also toggling its expanded state.
    @tree_click_pending_path =
      if !repeated_click && !has_ctrl && !has_shift &&
         %i[subject source].include?(node[:type])
        path
      end

    true
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end

  def handle_mouse_tree_move_drag(x, y)
    focus_before_switch = @active_focus
    return false unless @tree_move_dragging

    @tree_move_drag_x = x
    @tree_move_drag_y = y

    @mouse_x = x
    @mouse_y = y
    @mouse_hover_active = true

    true
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end

  def handle_mouse_tree_drag(x, y)
    return false unless @tree_drag_selecting
    return false unless @tree && @tree_state

    @tree_drag_x = x
    @tree_drag_y = y
    @mouse_hover_active = false
    region = @tree_mouse_region

    return false unless region

    top_y = region[:y] + 1
    bottom_y = region[:y] + region[:height] - 2
    y = [[y, top_y].max, bottom_y].min
    nodes = @tree.visible_nodes

    return false if nodes.nil? || nodes.empty?

    viewport_start = (@tree_mouse_viewport_start || 0).to_i
    index = y - (region[:y] + 1) + viewport_start
    index = [[index, 0].max, nodes.length - 1].min

    return false if index == @tree_drag_last_index

    update_tree_range_selection(
      nodes,
      @tree_drag_last_index,
      index
    )

    @tree_drag_last_index = index

    true
  end

  def check_tree_mouse_drag_autoscroll
    return unless @tree_drag_selecting
    return unless @tree && @tree_state

    region = @tree_mouse_region
    return unless region

    x = @tree_drag_x
    y = @tree_drag_y
    return if x.nil? || y.nil?

    return unless x >= region[:x] &&
                  x < region[:x] + region[:width]

    direction =
      if y <= region[:y] + 1
        :up
      elsif y >= region[:y] + region[:height] - 2
        :down
      end

    return unless direction

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return if @tree_drag_autoscroll_at &&
              now - @tree_drag_autoscroll_at < 0.1

    return unless handle_mouse_tree_scroll(x, y, direction)

    @tree_drag_autoscroll_at = now
    handle_mouse_tree_drag(x, y)
  end

  def handle_mouse_tree_context_menu(x, y)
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
      return true if @popup.active_popup[:context_menu_source] == :tree

      # Een contextmenu uit het andere paneel vervangen door dit paneelmenu.
      @popup.close
    end

    settings = AppConfig.settings

    region = @tree_mouse_region
    return false unless region
    return false unless @tree && @tree_state

    return false unless x >= region[:x] + 1 &&
                        x < region[:x] + region[:width] - 1

    return false unless y >= region[:y] + 1 &&
                        y < region[:y] + region[:height] - 1

    viewport_start = (@tree_mouse_viewport_start || 0).to_i
    index = y - (region[:y] + 1) + viewport_start

    nodes = @tree.visible_nodes

    unless nodes && index >= 0 && index < nodes.length
      close_command_mode_for_mouse(:tree)

      @sort_indicator_visible = false if @active_focus == :table
      @active_focus = :tree
      @last_focus = :tree
      return true
    end

    node = nodes[index]
    @context_menu_node = node
    node_expanded = node[:type] != :deck && @tree.expanded?(node[:path])

    # Like the table context menu, set the cursor/context target without
    # adding an unselected item to the existing multi-selection.
    @tree_state.select(index)
    @tree_state.selected = index if @tree_state.respond_to?(:selected=)
    @tree.selected_path = node[:path]
    @selected_tree_type = node[:type]

    close_command_mode_for_mouse(:tree)

    @sort_indicator_visible = false if @active_focus == :table
    @active_focus = :tree
    @last_focus = :tree

    sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)

    @popup.show(
      title: '',
      type: :context_menu,
      alignment: :left
    ) do |form_data|
      true
    end

    context_items = [
      settings.language_string(:tree_context_undo),
      settings.language_string(:tree_context_redo),
      :separator,
      settings.language_string(:tree_context_add),
      settings.language_string(:tree_context_rename),
      settings.language_string(:tree_context_delete),
      settings.language_string(:context_reset),
      settings.language_string(:context_dedup),
      :separator,
      settings.language_string(:tree_context_search),
      settings.language_string(:tree_context_replace),
      :separator
    ]

    context_actions = [
      :undo,
      :redo,
      nil,
      :add,
      :rename,
      :delete,
      :reset,
      :dedup,
      nil,
      :search,
      :replace,
      nil
    ]

    if node[:type] == :deck
      context_items << settings.language_string(:tree_context_study)
      context_actions << :study_submenu
    end

    # Keep Generate contexts as a standalone action immediately below Study,
    # matching the deck-table context-menu layout. Non-deck menus already end
    # with a separator after Search/Replace.
    if node[:type] == :deck
      context_items << :separator
      context_actions << nil
    end
    unless node[:type] == :deck
      context_items << (node_expanded ? 'Collapse' : 'Expand')
      context_actions << :toggle_expand
      context_items << :separator
      context_actions << nil
    end

    # Keep Generate contexts as the final item, matching the other context menus.
    context_items << settings.language_string(:tree_context_generate_contexts)
    context_actions << :generate_tree_contexts

    @popup.active_popup[:context_menu_source] = :tree
    @popup.active_popup[:items] = context_items
    @popup.active_popup[:actions] = context_actions
    @popup.active_popup[:disabled_actions] = []

    if node[:type] == :deck
      @popup.active_popup[:submenu_items] = []
      @popup.active_popup[:submenu_options] = [
        settings.language_string(:study_drill_title),
        settings.language_string(:study_quiz_title),
        settings.language_string(:study_multiple_choice_title),
        settings.language_string(:study_play_memory_title),
        settings.language_string(:study_play_two_of_a_kind_title)
      ]

      @popup.active_popup[:submenu_actions] = %w[1 2 3 4 5]
      @popup.active_popup[:submenu_selected_index] = 0
      @popup.active_popup[:submenu_hovered] = false
    else
      @popup.active_popup[:submenu_items] = []
      @popup.active_popup[:submenu_actions] = []
    end

    @popup.active_popup[:disabled_actions] << :undo if @undo_stack.nil? || @undo_stack.empty?
    @popup.active_popup[:disabled_actions] << :redo if @redo_stack.nil? || @redo_stack.empty?

    @popup.active_popup[:x] = x
    @popup.active_popup[:y] = y
    @popup.active_popup[:selected_index] = 0

    @active_focus = :popup

    true
  ensure
    finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
  end

  def handle_mouse_context_menu_hover(x, y)
    return false unless @popup&.active?

    active_popup = @popup.active_popup
    popup = active_popup[:form_context_menu] || active_popup
    return false unless popup[:type] == :context_menu
    items = popup[:items] || []
    return false if items.empty?

    x0 = popup[:x].to_i
    y0 = popup[:y].to_i
    width = items.map { |item| item.to_s.length }.max.to_i + 4

    submenu_items = popup[:submenu_items] || []

    # Eerst het submenu controleren.
    unless submenu_items.empty?
      submenu_x = popup[:submenu_x] || (x0 + width - 1)
      submenu_y = popup[:submenu_y] || (y0 + 1 + popup[:selected_index].to_i)
      submenu_width = popup[:submenu_width] ||
                      (submenu_items.map { |item| item.to_s.length }.max.to_i + 4)

      submenu_index = y - submenu_y - 1

      if x >= submenu_x && x < submenu_x + submenu_width - 1 &&
         submenu_index >= 0 && submenu_index < submenu_items.length

        changed = popup[:submenu_hovered] != true ||
                  popup[:submenu_selected_index] != submenu_index

        popup[:submenu_hovered] = true
        popup[:submenu_selected_index] = submenu_index

        return changed
      end
    end

    # Daarna het hoofdmenu.
    index = y - y0 - 1

    if x >= x0 && x < x0 + width - 1 &&
       index >= 0 && index < items.length &&
       items[index] != :separator

      changed = popup[:selected_index] != index

      popup[:selected_index] = index
      action = popup[:actions][index]

      if popup[:context_menu_source] == :table
        settings = AppConfig.settings

        case action
        when :sort_submenu
          new_submenu_items = [
            settings.language_string(:table_header_field1),
            settings.language_string(:table_header_field2),
            settings.language_string(:table_header_field3),
            settings.language_string(:table_header_field4)
          ]
          new_submenu_actions = %w[1 2 3 4]

        when :study_submenu
          if popup[:verb_table_context] == true
            new_submenu_items = [
              settings.language_string(:study_verb_drill_title),
              settings.language_string(:study_spot_differences_title)
            ]
            new_submenu_actions = %w[1 2]
          else
            new_submenu_items = [
              settings.language_string(:study_drill_title),
              settings.language_string(:study_quiz_title),
              settings.language_string(:study_multiple_choice_title),
              settings.language_string(:study_play_memory_title),
              settings.language_string(:study_play_two_of_a_kind_title)
            ]
            new_submenu_actions = %w[1 2 3 4 5]
          end

        else
          new_submenu_items = []
          new_submenu_actions = []
        end
      else
        new_submenu_items =
          action == :study_submenu ? popup[:submenu_options] : []
        new_submenu_actions =
          action == :study_submenu ? %w[1 2 3 4 5] : []
      end

      changed ||= popup[:submenu_items] != new_submenu_items
      changed ||= popup[:submenu_actions] != new_submenu_actions

      popup[:submenu_items] = new_submenu_items
      popup[:submenu_actions] = new_submenu_actions
      popup[:submenu_hovered] = false

      return changed
    end

    false
  end

  def close_tree_context_menu_for_panel_click(target_panel = nil)
    return false unless @popup&.active?
    return false unless @popup.active_popup[:type] == :context_menu
    return false if target_panel && @popup.active_popup[:context_menu_source] == target_panel

    @popup.close
    true
  end

  def complete_tree_mouse_click
    path = @tree_click_pending_path
    @tree_click_pending_path = nil

    return false unless path
    return false if @tree_long_press_triggered
    return false unless @tree

    node = @tree.visible_nodes&.find { |item| item[:path] == path }
    return false unless node && %i[subject source].include?(node[:type])

    expanded = @tree.expanded_paths&.include?(path)
    @tree.toggle_expand(path, force_open: !expanded)
    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
    sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)
    true
  end

  def check_tree_long_press
    started_at = @tree_long_press_started_at
    path = @tree_long_press_path

    return unless started_at && path
    return if @tree_long_press_triggered
    return if @popup&.active?

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return if now - started_at < 0.5

    node = @tree&.visible_nodes&.find { |item| item[:path] == path }
    return unless node
    return unless %i[subject source deck].include?(node[:type])

    @tree_long_press_triggered = true
    @tree_click_pending_path = nil
    # Voorkom dat de volgende klik als dubbelklik wordt gezien.
    @tree_last_click_index = nil
    @tree_last_click_time = nil
    @tree_drag_selecting = false
    @tree_drag_anchor = nil
    @tree_drag_last_index = nil
    reset_tree_shift_selection

    trigger_rename_popup('R', node)
  end

  def handle_mouse_tree_scroll(x, y, direction)
    region = @tree_mouse_region
    return false unless region
    return false unless @tree && @tree_state

    inside_region =
      if @tree_drag_selecting
        x >= region[:x] &&
          x < region[:x] + region[:width]
      else
        x >= region[:x] + 1 &&
          x < region[:x] + region[:width] - 1 &&
          y >= region[:y] + 1 &&
          y < region[:y] + region[:height] - 1
      end

    return false unless inside_region

    nodes = @tree.visible_nodes
    return false if nodes.nil? || nodes.empty?

    current = (@tree_page_viewport_start || @tree_state.offset || 0).to_i
    visible_height = [(@tree_visible_height || 1).to_i, 1].max
    max_offset = [nodes.length - visible_height, 0].max

    new_offset = if direction == :up
                   [current - 1, 0].max
                 else
                   [current + 1, max_offset].min
                 end

    return false if new_offset == current

    @tree_mouse_scroll_active = true
    @tree_page_viewport_start = new_offset

    set_tree_page_offset(new_offset)

    @tree_mouse_viewport_start = new_offset
    @tree_viewport_render_lock = new_offset
    true
  end

  def move_selected_tree_items(target_path)
    return 0 unless target_path.is_a?(Array)

    nodes = @tree&.visible_nodes || []
    target_node = nodes.find { |node| node[:path] == target_path }
    return 0 unless target_node

    selected_paths = Array(@selected_tree_paths).dup
    current_path = @tree&.selected_path

    # Zonder meervoudige selectie verplaatsen we het huidige Tree-item.
    selected_paths = [current_path] if selected_paths.empty? && current_path
    return 0 if selected_paths.empty?

    selected_nodes = selected_paths.filter_map do |path|
      nodes.find { |node| node[:path] == path }
    end

    return 0 if selected_nodes.empty?
    return 0 unless selected_nodes.length == selected_paths.length

    selected_types = selected_nodes.map { |node| node[:type] }.uniq
    return 0 unless selected_types.length == 1

    item_type = selected_types.first
    target_type = target_node[:type]

    valid_move =
      (item_type == :deck && target_type == :source) ||
      (item_type == :source && target_type == :subject)

    return 0 unless valid_move

    # Een item mag niet naar zijn eigen huidige ouder worden verplaatst.
    return 0 if selected_nodes.any? do |node|
      node[:parent]&.id.to_s == target_node[:object]&.id.to_s
    end

    items = selected_nodes.map { |node| node[:object] }
    return 0 if items.any?(&:nil?)
    return 0 if items.any? { |item| item.equal?(target_node[:object]) }

    # Bewaar de oorspronkelijke ouder en positie van ieder item.
    move_entries = selected_nodes.map do |node|
      parent = node[:parent]
      collection =
        if item_type == :deck
          parent&.decks
        else
          parent&.sources
        end

      return 0 unless collection

      index = collection.index { |item| item.equal?(node[:object]) }
      return 0 if index.nil?

      {
        item: node[:object],
        parent: parent,
        index: index,
        collection: collection
      }
    end

    target_collection =
      if target_type == :source
        target_node[:object].decks
      else
        target_node[:object].sources
      end

    return 0 unless target_collection
    return 0 if move_entries.any? { |entry| target_collection.include?(entry[:item]) }

    lbl_subject = 'Subject'
    lbl_source = 'Source'
    lbl_deck = 'Deck'

    blueprint_sub = @library.subjects.compact.first
    blueprint_src = @library.subjects.map(&:sources).flatten.compact.first
    blueprint_deck = blueprint_src ? blueprint_src.decks.compact.first : nil

    subject_class = blueprint_sub ? blueprint_sub.class : Struct.new(:name, :sources)
    source_class = blueprint_src ? blueprint_src.class : Struct.new(:name, :decks)
    deck_class = blueprint_deck ? blueprint_deck.class : Struct.new(:name, :cards)

    # Eén undo-snapshot voor de volledige verplaatsing.
    allow_snapshot!
    save_history_snapshot(
      target: { type: :tree, path: current_path.map(&:to_s) }
    )

    # Verwijder per ouder van achter naar voren, zodat indices kloppen.
    move_entries.group_by { |entry| entry[:collection].object_id }.each_value do |entries|
      entries.sort_by { |entry| -entry[:index] }.each do |entry|
        entry[:collection].delete_at(entry[:index])
      end
    end

    # Voeg toe in de volgorde waarin de items in de Tree geselecteerd zijn.
    target_collection.concat(items)

    repair_tree_minimum_structure(
      subject_class, source_class, deck_class,
      lbl_subject, lbl_source, lbl_deck
    )

    @library_dirty = true

    @selected_tree_paths = []
    reset_tree_shift_selection
    @tree_drag_selecting = false
    @tree_drag_anchor = nil
    @tree_drag_last_index = nil

    items.length
  end
end
