class RatatuiRubyApp
  def tree_hover_background(background, foreground)
    valid_color = /\A#(?:[0-9a-fA-F]{6})\z/

    return nil unless background.is_a?(String) &&
                      background.match?(valid_color)

    return nil unless foreground.is_a?(String) &&
                      foreground.match?(valid_color)

    bg_rgb = background[1..].scan(/../).map { |value| value.to_i(16) }
    fg_rgb = foreground[1..].scan(/../).map { |value| value.to_i(16) }

    strength = 0.30

    adjusted = bg_rgb.zip(fg_rgb).map do |bg, fg|
      (bg + (fg - bg) * strength).round
    end

    format('#%02X%02X%02X', *adjusted)
  end

  # =========================================================================
  # HELPER: BUILD INDIVIDUAL TREE ROWS WITH RIGHT-SIDE HIGHLIGHTING
  # =========================================================================
  def build_tree_spans(node, is_selected, is_tree_visually_active,
                       panel_width = nil, is_hovered = false,
                       is_drop_target = false, hide_selection_background = false)
    @selected_tree_paths ||= []

    prefix_string = build_tree_prefix_string(node)
    is_node_marked = @selected_tree_paths.include?(node[:path])
    effective_panel_width = panel_width ? [panel_width.to_i, 1].max : 30

    base_style = build_tree_base_style(
      is_selected,
      is_tree_visually_active
    )

    tree_context_target =
      is_selected &&
      defined?(@popup) && @popup&.active? &&
      @popup.active_popup[:type] == :context_menu &&
      @popup.active_popup[:context_menu_source] != :table

    # Keep the context-menu target identifiable with a subdued cursor.
    if tree_context_target
      settings = AppConfig.settings
      base_style = {
        fg: settings.theme_item(:selected_row_foreground),
        bg: settings.theme_item(:selected_row_background),
        modifiers: []
      }
    end

    # Keep the selected Tree-symbol colors while masking only the row
    # background that would otherwise make the hidden cursor visible.
    if is_selected && hide_selection_background && !tree_context_target
      base_style = base_style.dup
      base_style[:bg] = AppConfig.settings.theme_item(:background)
    end

    if is_hovered && !is_selected
      settings = AppConfig.settings

      hover_background = tree_hover_background(
        settings.theme_item(:background),
        settings.theme_item(:foreground)
      )

      base_style = base_style.dup
      base_style[:bg] = hover_background if hover_background
    end

    if is_drop_target
      settings = AppConfig.settings

      base_style = {
        fg: settings.theme_item(:selected_row_foreground),
        bg: settings.theme_item(:selected_row_background),
        modifiers: [:bold]
      }
    end

    # Meet de prefix in echte terminalcellen.
    direction_marks = /[\u200E\u200F\u202A-\u202E\u2066-\u2069]/

    clean_prefix = prefix_string.gsub(direction_marks, '')
    prefix_width = Unicode::DisplayWidth.of(clean_prefix)

    rtl_name = tree_text_rtl?(node[:name])

    # Reserveer één cel tussen de naam en de rechterrand.
    name_indent = prefix_width + 1

    @tree_highlight_original_name = node[:name].to_s

    name_string = truncate_node_name(
      node[:name],
      name_indent,
      effective_panel_width
    )

    highlight_style = build_tree_highlight_style(base_style)

    tree_context_menu_open =
      defined?(@popup) && @popup&.active? &&
      @popup.active_popup[:type] == :context_menu &&
      @popup.active_popup[:context_menu_source] != :table

    # Keep Tree symbols fully bright while their own context menu is open.
    prefix_visually_active = is_tree_visually_active || tree_context_menu_open

    prefix_spans = build_tree_prefix_spans(
      node,
      is_selected,
      prefix_visually_active,
      is_node_marked,
      base_style
    )

    name_spans, visual_name_string = build_tree_name_spans(
      name_string,
      base_style,
      highlight_style,
      is_selected
    )

    # Bereken ook de naam in terminalcellen, niet in graphemes.
    clean_visual_name = visual_name_string.gsub(direction_marks, '')
    name_width = Unicode::DisplayWidth.of(clean_visual_name)

    remaining_spaces = [
      effective_panel_width - prefix_width - name_width,
      0
    ].max

    if rtl_name
      # RTL: verdeel de vrije ruimte vóór de naam en na de naam.
      # Always reserve one cell on the right.
      if remaining_spaces.positive?
        left_padding = remaining_spaces - 1

        if left_padding.positive?
          name_spans.unshift(
            RatatuiRuby::Text::Span.new(
              content: "\u00A0" * left_padding,
              style: base_style
            )
          )
        end

        name_spans << RatatuiRuby::Text::Span.new(
          content: "\u00A0",
          style: base_style
        )
      end
    elsif remaining_spaces.positive?
      # LTR: preserve the existing left-aligned name.
      name_spans << RatatuiRuby::Text::Span.new(
        content: "\u00A0" * remaining_spaces,
        style: base_style
      )
    end

    # Build the row with the existing padding first.
    all_spans = prefix_spans + name_spans
    tree_line = RatatuiRuby::Text::Line.new(spans: all_spans)

    if rtl_name
      # Gebruik dezelfde breedtemeting als de tree-renderer.
      measured_width = tree_line.width.to_i
      missing_width = [
        effective_panel_width - measured_width,
        0
      ].max

      if missing_width.positive?
        # Corrigeer alleen de ruimte vóór de RTL-naam.
        # Preserve the prefix, icons, and existing right margin.
        correction_span = RatatuiRuby::Text::Span.new(
          content: "\u00A0" * missing_width,
          style: base_style
        )

        tree_line = RatatuiRuby::Text::Line.new(
          spans: prefix_spans + [correction_span] + name_spans
        )
      end
    end

    tree_line
  end

  private

  def tree_text_rtl?(text)
    first_letter = text.to_s.each_char.find do |char|
      char.match?(/\p{L}/)
    end

    return false unless first_letter

    first_letter.match?(/\p{Hebrew}/) ||
      first_letter.match?(/\p{Arabic}/)
  end

  def truncate_node_name(name, current_indent, panel_width)
    name_str = name.to_s
    max_width = panel_width - current_indent

    @tree_visible_layout = []
    @tree_visible_prefix_text = ''
    @tree_visible_suffix_text = ''

    return '' if max_width <= 0

    tmp_field = RatinField.new
    tmp_field.text = name_str
    layout = tmp_field.visual_layout
    visual_text = layout.map { |item| item[:char] }.join

    if Unicode::DisplayWidth.of(visual_text) <= max_width
      @tree_visible_layout = layout
      return "\u2066#{visual_text}\u2069"
    end

    is_rtl = tree_text_rtl?(name_str)
    target_space = [max_width - 1, 0].max
    clusters = layout

    query = defined?(@last_tree_search_query) ? @last_tree_search_query.to_s : ''
    search_active = !query.strip.empty? &&
                    defined?(@tree_search_matches) &&
                    @tree_search_matches &&
                    !@tree_search_matches.empty?

    match_positions = []

    if search_active
      strict = defined?(@tree_case_sensitive) &&
               (@tree_case_sensitive == true ||
                @tree_case_sensitive.to_s.strip.downcase == 'true')

      begin
        regex = Regexp.new(
          Regexp.escape(query),
          strict ? 0 : Regexp::IGNORECASE
        )

        name_str.to_enum(:scan, regex).each do
          match = Regexp.last_match
          start_cp = name_str[0...match.begin(0)].to_s.codepoints.length
          end_cp = start_cp + match[0].codepoints.length

          clusters.each_with_index do |item, index|
            indices = item[:logical_indices] || []
            match_positions << index if indices.any? { |cp| cp >= start_cp && cp < end_cp }
          end

          break unless match_positions.empty?
        end
      rescue RegexpError
        match_positions = []
      end
    end

    retained_layout = []
    prefix_text = ''
    suffix_text = ''

    unless match_positions.empty? || target_space <= 0
      left = match_positions.min
      right = match_positions.max

      match_width = clusters[left..right].sum do |item|
        Unicode::DisplayWidth.of(item[:char])
      end

      if match_width <= target_space
        budget = target_space
        current_width = match_width
        expand_left = true

        while true
          left_width = if left.positive?
                         Unicode::DisplayWidth.of(clusters[left - 1][:char])
                       else
                         Float::INFINITY
                       end

          right_width = if right < clusters.length - 1
                          Unicode::DisplayWidth.of(clusters[right + 1][:char])
                        else
                          Float::INFINITY
                        end

          break if !left_width.finite? && !right_width.finite?

          added = false

          if expand_left
            if left_width.finite? && current_width + left_width <= budget
              left -= 1
              current_width += left_width
              added = true
            elsif right_width.finite? && current_width + right_width <= budget
              right += 1
              current_width += right_width
              added = true
            end
          elsif right_width.finite? && current_width + right_width <= budget
            right += 1
            current_width += right_width
            added = true
          elsif left_width.finite? && current_width + left_width <= budget
            left -= 1
            current_width += left_width
            added = true
          end

          break unless added

          expand_left = !expand_left
        end

        retained_layout = clusters[left..right]
        prefix_text = left.positive? ? '…' : ''
        suffix_text = right < clusters.length - 1 ? '…' : ''
      end
    end

    if retained_layout.empty?
      current_width = 0

      if is_rtl
        clusters.reverse_each do |item|
          width = Unicode::DisplayWidth.of(item[:char])
          break if current_width + width > target_space

          retained_layout.unshift(item)
          current_width += width
        end

        prefix_text = ' ' * (target_space - current_width) + '…'
      else
        clusters.each do |item|
          width = Unicode::DisplayWidth.of(item[:char])
          break if current_width + width > target_space

          retained_layout << item
          current_width += width
        end

        suffix_text = ' ' * (target_space - current_width) + '…'
      end
    end

    @tree_visible_layout = retained_layout
    @tree_visible_prefix_text = prefix_text
    @tree_visible_suffix_text = suffix_text

    visible_text = prefix_text +
                   retained_layout.map { |item| item[:char] }.join +
                   suffix_text

    "\u2066#{visible_text}\u2069"
  end

  def build_tree_prefix_string(node)
    is_global_match = defined?(@global_search_active) && @global_search_active &&
                      node[:type] == :deck &&
                      defined?(@global_search_matched_deck_ids) &&
                      @global_search_matched_deck_ids.include?(node[:path].to_s)

    mark_indicator = if is_global_match
                       '*'
                     else
                       @selected_tree_paths.include?(node[:path]) ? '▍' : ' '
                     end

    indentation = ' ' * node[:depth]
    indentation += ' ' if node[:type] == :source
    indentation += '  ' if node[:type] == :deck
    icon = build_tree_icon(node)

    # FIX: Geen rondslingerende \u200E marker meer aan het einde,
    # name isolation handles the bidi boundary from this point onward.
    "\u00A0#{mark_indicator}#{indentation}#{icon}"
  end

  def build_tree_icon(node)
    case node[:type]
    when :subject then @tree.expanded_paths.include?(node[:path]) ? '▼ ' : '▶ '
    when :source  then @tree.expanded_paths.include?(node[:path]) ? '▽ ' : '▷ '
    when :deck    then '■ '
    else ''
    end
  end

  def build_tree_base_style(is_selected, is_tree_visually_active)
    settings = AppConfig.settings

    fg = settings.theme_item(:selected_row_foreground)
    bg = settings.theme_item(:selected_row_background)
    background = settings.theme_item(:background)
    foreground = settings.theme_item(:foreground)

    has_active_error_alert =
      defined?(@status_message) && !@status_message.nil?

    popup_is_active =
      (defined?(@popup) && @popup &&
        @popup.respond_to?(:active?) && @popup.active?) ||
      (defined?(@active_focus) && @active_focus.to_s == 'popup')

    tree_context_menu_open =
      defined?(@popup) && @popup&.active? &&
      @popup.active_popup[:type] == :context_menu &&
      @popup.active_popup[:context_menu_source] != :table

    is_tree_focused =
      tree_context_menu_open ||
      (
        !has_active_error_alert &&
        !popup_is_active &&
        (
          is_tree_visually_active ||
          @active_focus == :tree ||
          (@active_focus == :replace_mode && @last_focus == :tree)
        )
      )

    active_popup_type = begin
      @popup.active_popup[:type].to_sym
    rescue StandardError
      nil
    end

    is_overlay_active =
      has_active_error_alert ||
      (popup_is_active && !tree_context_menu_open) ||
      (%i[popup menu command_mode].include?(@active_focus) && !tree_context_menu_open) ||
      %i[help about form].include?(active_popup_type)

    came_from_tree =
      (defined?(@focus_before_help) && @focus_before_help == :tree) ||
      (defined?(@cockpit_panel_anchor) && @cockpit_panel_anchor == :tree) ||
      (defined?(@last_focus) && @last_focus == :tree)

    came_from_table =
      (defined?(@focus_before_help) && @focus_before_help == :table) ||
      (defined?(@cockpit_panel_anchor) && @cockpit_panel_anchor == :table) ||
      (defined?(@menu_origin_focus) && @menu_origin_focus == :table) ||
      (defined?(@last_focus) && @last_focus == :table)

    # When the command line is opened from the Tree, retain its selected
    # row as a dimmed cursor, matching the Table's overlay behavior.
    if is_overlay_active
      if is_selected && @active_focus == :command_mode && came_from_tree
        return { fg: fg, bg: bg, modifiers: [:dim] }
      end

      return { fg: foreground, bg: background, modifiers: [:dim] }
    end

    if is_tree_focused
      return is_selected ? { fg: fg, bg: bg } : { fg: foreground, bg: background }
    end

    { fg: foreground, bg: background, modifiers: [:dim] }
  end

  def build_tree_highlight_style(base_style)
    settings = AppConfig.settings

    {
      fg: settings.theme_item(:background),
      bg: settings.theme_item(:search_results_background),
      modifiers: []
    }
  end

  def build_tree_prefix_span(prefix_string, base_style, is_selected, is_tree_visually_active)
    prefix_style = base_style.dup
    settings = AppConfig.settings

    unless is_selected
      if is_tree_visually_active
        # 🌟 VENSTER IS ACTIEF: Alle tekens en verbindingslijnen branden
        # always use the bright cyberpunk accent color.
        prefix_style[:fg] = settings.theme_item(:tree_symbol)
        prefix_style[:modifiers] = []
      else
        # 💤 VENSTER IS INACTIEF: Zodra je de Tree verlaat, dimmen alle
        # tekens direct viltstrak mee naar de achtergrond-stand!
        prefix_style[:fg] = settings.theme_item(:tree_symbol)
        prefix_style[:modifiers] = [:dim]
      end
    end

    RatatuiRuby::Text::Span.new(content: prefix_string, style: prefix_style)
  end

  def build_tree_prefix_spans(node, is_selected, is_tree_visually_active, is_node_marked, row_style)
    settings = AppConfig.settings
    row_style ||= build_tree_base_style(is_selected, is_tree_visually_active)
    row_bg = row_style[:bg] || settings.theme_item(:background)
    spans = []

    is_global_match = defined?(@global_search_active) && @global_search_active &&
                      node[:type] == :deck &&
                      defined?(@global_search_matched_deck_ids) &&
                      @global_search_matched_deck_ids.include?(node[:path].to_s)

    # Left padding preserves the row background, including under the cursor.
    spans << build_tree_prefix_span(
      "\u00A0", row_style, is_selected, is_tree_visually_active
    )

    spans << if is_global_match
               # THE DIM CONDITIONAL DISPATCHER:
               # Setup base styling colors for your system-wide lookup indicators
               asterisk_style = {
                 fg: settings.theme_item(is_selected ? :selected_row_foreground : :window_shortcut_section),
                 bg: row_bg,
                 modifiers: []
               }

               # Append structural modifiers dynamically based on structural visibility states
               asterisk_style = {
                 fg: settings.theme_item(is_selected ? :selected_row_foreground : :window_shortcut_section),
                 bg: row_bg,
                 modifiers: is_tree_visually_active ? [] : [:dim]
               }

               RatatuiRuby::Text::Span.new(content: '*', style: asterisk_style)
             elsif is_node_marked
               indicator_style = {
                 fg: settings.theme_item(
                   is_selected ? :selected_row_foreground : :selected_row_background
                 ),
                 bg: row_bg
               }
               indicator_style[:modifiers] = [:dim] unless is_selected
               indicator_style[:modifiers] = [:dim] if Array(row_style[:modifiers]).include?(:dim)

               RatatuiRuby::Text::Span.new(content: '▍', style: indicator_style)
             else
               build_tree_prefix_span(' ', row_style, is_selected, is_tree_visually_active)
             end

    indentation = ' ' * node[:depth]
    indentation += ' ' if node[:type] == :source
    indentation += '  ' if node[:type] == :deck
    icon = build_tree_icon(node)

    spans << build_tree_prefix_span(
      "#{indentation}#{icon}\u200E",
      row_style,
      is_selected,
      is_tree_visually_active
    )

    spans
  end

  def build_tree_name_spans(name_string, base_style, highlight_style, is_selected = false)
    clean_name = name_string.gsub(/[\u2066\u2069]/, '')

    # Zoekposities komen uit de oorspronkelijke logische tekst.
    original_name = @tree_highlight_original_name.to_s
    highlight_map = build_tree_highlight_map(clean_name, original_name)

    active_lang = AppConfig.settings.language
    is_handwritten = AppConfig.settings.handwritten?(active_lang)

    name_spans = build_tree_visual_name_spans(
      clean_name,
      highlight_map,
      base_style,
      highlight_style,
      is_selected,
      is_handwritten
    )

    protected_spans = [
      RatatuiRuby::Text::Span.new(content: "\u2066", style: base_style)
    ] + name_spans + [
      RatatuiRuby::Text::Span.new(content: "\u2069", style: base_style)
    ]

    [protected_spans, clean_name]
  end

  def build_tree_highlight_map(visual_name_string, original_name = nil)
    highlight_map = Array.new(visual_name_string.length, false)

    query = defined?(@last_tree_search_query) ? @last_tree_search_query.to_s : ''
    active = !query.strip.empty? &&
             defined?(@tree_search_matches) &&
             @tree_search_matches &&
             !@tree_search_matches.empty?

    return highlight_map unless active

    strict = defined?(@tree_case_sensitive) &&
             (@tree_case_sensitive == true ||
              @tree_case_sensitive.to_s.strip.downcase == 'true')

    folding = defined?(@tree_folding) && @tree_folding == true
    regex_mode = defined?(@tree_regex_mode) && @tree_regex_mode == true

    begin
      regex = if regex_mode
                flags = strict ? 0 : Regexp::IGNORECASE
                build_user_regex(query, flags)
              else
                build_script_insensitive_regex(query, strict, folding)
              end
    rescue RegexpError
      return highlight_map
    end

    raw = (original_name || visual_name_string).to_s
    matched_indices = {}

    if regex_mode
      raw.to_enum(:scan, regex).each do
        match = Regexp.last_match
        start_cp = raw[0...match.begin(0)].to_s.codepoints.length
        end_cp = start_cp + match[0].codepoints.length
        (start_cp...end_cp).each { |index| matched_indices[index] = true }
      end
    else
      nfd_chars = []
      nfd_to_raw = []

      raw.each_char.with_index do |char, raw_index|
        char.unicode_normalize(:nfd).each_char do |nfd_char|
          nfd_chars << nfd_char
          nfd_to_raw << raw_index
        end
      end

      nfd_text = nfd_chars.join

      nfd_text.to_enum(:scan, regex).each do
        match = Regexp.last_match
        (match.begin(0)...match.end(0)).each do |nfd_index|
          raw_index = nfd_to_raw[nfd_index]
          matched_indices[raw_index] = true if raw_index
        end
      end
    end

    return highlight_map if matched_indices.empty?

    visible_layout = @tree_visible_layout || []
    prefix_text = @tree_visible_prefix_text.to_s
    suffix_text = @tree_visible_suffix_text.to_s

    # Keep the prefix, such as an ellipsis or padding spaces, unhighlighted.
    offset = prefix_text.length

    visible_layout.each do |item|
      cluster = item[:char].to_s

      indices = item[:logical_indices] ||
                (item[:logical_index]...item[:logical_end]).to_a

      matched = indices.any? { |index| matched_indices[index] }

      cluster.length.times do |i|
        highlight_map[offset + i] = matched
      end

      offset += cluster.length
    end

    # Keep the suffix, such as an ellipsis, unhighlighted.
    offset += suffix_text.length

    highlight_map
  rescue Regexp::TimeoutError
    notify_regex_timeout
    highlight_map
  end

  def build_tree_visual_name_spans(visual_name_string, highlight_map, base_style, highlight_style, is_selected = false,
                                   is_handwritten = false)
    return [] if visual_name_string.empty?

    spans = []
    segment = +''
    highlighted = nil

    # STEP 2: FINE-GRAINED CHARACTER CHARACTER CLASSIFICATION
    # To prevent numbers and western structural keywords from tilting across ANY language,
    # we break the text string into clean structural character segments.
    is_latin_or_common = lambda do |char|
      char =~ /\A[\p{Latin}0-9\s[:punct:]]\z/
    end

    visual_name_string.chars.each_with_index do |char, idx|
      current_highlight = highlight_map[idx]

      # Group the text segments by combining highlight status AND character script type
      char_type_changed = !segment.empty? && (is_latin_or_common.call(segment[-1]) != is_latin_or_common.call(char))

      if highlighted.nil?
        highlighted = current_highlight
        segment << char
      elsif highlighted == current_highlight && !char_type_changed
        segment << char
      else
        # Process the accumulated segment cluster string cleanly
        apply_hw = is_handwritten && !is_latin_or_common.call(segment[-1])
        spans << build_tree_name_span(segment, highlighted, base_style, highlight_style, is_selected, apply_hw)

        segment = +'' << char
        highlighted = current_highlight
      end
    end

    unless segment.empty?
      apply_hw = is_handwritten && !is_latin_or_common.call(segment[-1])
      spans << build_tree_name_span(segment, highlighted, base_style, highlight_style, is_selected, apply_hw)
    end
    spans
  end

  def build_tree_name_span(content, highlighted, base_style, highlight_style, is_selected = false,
                           apply_italic = false)
    settings = AppConfig.settings

    # Prepare standard styles using our verified universal script-gate boolean
    final_base = base_style.dup
    final_base[:modifiers] = Array(final_base[:modifiers]) | [:italic] if apply_italic

    final_highlight = highlight_style.dup
    final_highlight[:modifiers] = Array(final_highlight[:modifiers]) | [:italic] if apply_italic

    if highlighted && is_selected
      begin
        theme_fg = settings.theme_item(:background)
        theme_bg = settings.theme_item(:search_results_background)

        custom_combination_style = {
          fg: theme_fg,
          bg: theme_bg,
          modifiers: [:underlined]
        }
        custom_combination_style[:modifiers] << :italic if apply_italic

        return RatatuiRuby::Text::Span.new(content: content, style: custom_combination_style)
      rescue StandardError
        nil
      end
    end

    RatatuiRuby::Text::Span.new(content: content, style: highlighted ? final_highlight : final_base)
  end

  def append_tree_name_padding(name_spans, visual_name_string, prefix_string, panel_width, base_style)
    total_content_length = prefix_string.gsub(/[\u200E\u00A0]/, '').length + 1 + visual_name_string.length
    remaining_spaces = [panel_width - total_content_length, 0].max
    return unless remaining_spaces > 0

    name_spans << RatatuiRuby::Text::Span.new(
      content: "\u200E" + ("\u00A0" * remaining_spaces),
      style: base_style
    )
  end

  public

  # =========================================================================
  # RTL FIX: Sorteert lagen alfabetisch, rekening houdend met Unicode (RTL) structuren
  # =========================================================================
  def sort_library_tree_layers!
    return unless @library && @library.subjects

    # =========================================================================
    # NATUURLIJKE EN UNICODE-GENORMALISEERDE SORTEER-SLEUTEL (NIEUW)
    # 👉 Splitst de namen op in letters en cijferreeksen.
    # Convert numbers to integers; normalize letters to NFC and lowercase them.
    # Dit lost de '1, 10, 2' sorteerfout voor de volle 100% numeriek op!
    # =========================================================================
    natural_sort_key = lambda do |name_str|
      name_str.to_s.scan(/[^\d]+|\d+/).map do |chunk|
        chunk =~ /\d+/ ? chunk.to_i : chunk.to_s.unicode_normalize(:nfc).downcase
      end
    end

    # 1. Sorteer de parent Subjects
    @library.subjects.sort_by! { |sub| natural_sort_key.call(sub.name) }

    @library.subjects.each do |sub|
      next unless sub.sources

      # 2. Sorteer Sources binnen elk Subject
      sub.sources.sort_by! { |src| natural_sort_key.call(src.name) }

      sub.sources.each do |src|
        next unless src.decks

        # 3. Sort decks within each source (Imported 2 now correctly comes before Imported 10).
        src.decks.sort_by! { |deck| natural_sort_key.call(deck.name) }
      end
    end

    # Ververs de boomstructuur cache direct voor directe TUI-weergave
    @tree.refresh_nodes if defined?(@tree) && @tree&.respond_to?(:refresh_nodes)
  end

  # =========================================================================
  # CORE VIEW ROUTER: DRAW MIDDLE LEFT REGION (LIBRARY TREE) WITH BORDER FIX
  # =========================================================================
  def draw_middle_left_region(tui, frame, region)
    # Bewaar de schermpositie van het Tree-paneel voor muisklikken.
    @tree_mouse_region = {
      x: region.x,
      y: region.y,
      width: region.width,
      height: region.height
    }

    nodes = @tree.visible_nodes
    list_items = []

    inner_y = region.y + 1
    viewport_start = (@tree_mouse_viewport_start || 0).to_i

    hover_index = if @mouse_x && @mouse_y &&
                     @mouse_y >= inner_y &&
                     @mouse_y < region.y + region.height - 1
                    @mouse_y - inner_y + viewport_start
                  end

    drop_target_index = nil
    @table_move_drop_target_path = nil
    @tree_move_drop_target_path = nil

    moving_tree_paths = Array(@selected_tree_paths).dup
    moving_tree_paths = [@tree.selected_path] if moving_tree_paths.empty? && @tree&.selected_path

    moving_tree_nodes = moving_tree_paths.filter_map do |path|
      @tree.visible_nodes.find { |node| node[:path] == path }
    end

    moving_tree_types = moving_tree_nodes.map { |node| node[:type] }.uniq

    if @tree_move_dragging &&
       @mouse_x &&
       @mouse_y &&
       @mouse_x >= region.x + 1 &&
       @mouse_x < region.x + region.width - 1 &&
       @mouse_y >= inner_y &&
       @mouse_y < region.y + region.height - 1

      candidate_index = @mouse_y - inner_y + viewport_start
      candidate = nodes[candidate_index] if candidate_index >= 0

      valid_target =
        if moving_tree_types == [:deck]
          candidate && candidate[:type] == :source
        elsif moving_tree_types == [:source]
          candidate && candidate[:type] == :subject
        else
          false
        end

      same_parent = candidate && moving_tree_nodes.any? do |node|
        node[:parent]&.id.to_s == candidate[:object]&.id.to_s
      end

      if valid_target && !same_parent
        drop_target_index = candidate_index
        @tree_move_drop_target_path = candidate[:path].dup
      end
    elsif @table_move_dragging &&
          @mouse_x &&
          @mouse_y &&
          @mouse_x >= region.x + 1 &&
          @mouse_x < region.x + region.width - 1 &&
          @mouse_y >= inner_y &&
          @mouse_y < region.y + region.height - 1

      candidate_index = @mouse_y - inner_y + viewport_start

      if candidate_index >= 0 && candidate_index < nodes.length &&
         nodes[candidate_index][:type] == :deck
        drop_target_index = candidate_index
        @table_move_drop_target_path = nodes[candidate_index][:path].dup
      end
    end

    if @table_move_dragging &&
       @mouse_x &&
       @mouse_y &&
       @mouse_x >= region.x + 1 &&
       @mouse_x < region.x + region.width - 1 &&
       @mouse_y >= inner_y &&
       @mouse_y < region.y + region.height - 1

      candidate_index = @mouse_y - inner_y + viewport_start

      if candidate_index >= 0 && candidate_index < nodes.length &&
         nodes[candidate_index][:type] == :deck
        drop_target_index = candidate_index
        @table_move_drop_target_path = nodes[candidate_index][:path].dup
      end
    end

    panel_width = region.respond_to?(:width) ? region.width : region.area.width

    settings = AppConfig.settings
    bg_color = settings.theme_item(:background)

    popup_is_displayed =
      (defined?(@active_focus) && @active_focus.to_s == 'popup') ||
      (defined?(@popup) && @popup &&
        @popup.respond_to?(:active?) && @popup.active?)

    table_context_menu_open =
      defined?(@popup) && @popup&.active? &&
      @popup.active_popup[:type] == :context_menu &&
      @popup.active_popup[:context_menu_source] == :table

    tree_context_menu_open =
      defined?(@popup) && @popup&.active? &&
      @popup.active_popup[:type] == :context_menu &&
      !table_context_menu_open

    is_statusbar_search =
      defined?(@search_replace_origin_mode) &&
      @search_replace_origin_mode == :command_mode

    is_tree_visually_active =
      (
        @active_focus == :tree ||
        (@active_focus == :replace_mode && @last_focus == :tree)
      ) &&
      !popup_is_displayed &&
      !is_statusbar_search

    popup_from_menu =
      !tree_context_menu_open &&
      defined?(@active_focus) && @active_focus == :popup &&
      defined?(@menu_origin_focus) && !@menu_origin_focus.nil?

    # De ingebouwde lijstselectie moet ook buiten de rij-opbouw weten
    # wanneer de Tree achter een popup of menu staat.
    tree_overlay_active =
      popup_is_displayed || %i[menu popup].include?(@active_focus) ||
      tree_context_menu_open || table_context_menu_open

    # The context menu stores its actual Tree target separately from the
    # keyboard cursor. Use that target so right-clicking any row keeps it marked.
    tree_context_target_index =
      if tree_context_menu_open &&
         defined?(@context_menu_node) && @context_menu_node
        nodes.index { |node| node[:path] == @context_menu_node[:path] }
      end

    # Bouw de Tree-regels op.
    nodes.each_with_index do |node, index|
      current_cursor_row =
        defined?(@tree_state) && @tree_state ? @tree_state.selected : 0

      hide_tree_cursor =
        (%i[menu popup].include?(@active_focus) || popup_is_displayed) &&
        !(tree_context_menu_open || table_context_menu_open)

      menu_from_tree =
        @active_focus == :menu &&
        (@menu_origin_focus == :tree || @cockpit_panel_anchor == :tree)

      menu_from_table =
        @active_focus == :menu &&
        (@menu_origin_focus == :table || @cockpit_panel_anchor == :table)

      # Preserve the selected Tree row for menus opened from either panel.
      # Its cursor background is masked while the panel keeps its dim state.
      is_selected =
        if tree_context_menu_open
          index == tree_context_target_index
        else
          index == current_cursor_row &&
            (!hide_tree_cursor || menu_from_tree || menu_from_table)
        end

      is_hovered = !tree_context_menu_open && !table_context_menu_open &&
                   @active_focus.to_s != 'command_mode' &&
                   !@command_mode_visible &&
                   @mouse_hover_active &&
                   index == hover_index &&
                   @mouse_x >= region.x + 1 &&
                   @mouse_x < region.x + region.width - 1

      is_drop_target = index == drop_target_index

      line = build_tree_spans(
        node,
        is_selected,
        is_tree_visually_active,
        panel_width - 2,
        is_hovered,
        is_drop_target,
        menu_from_tree || menu_from_table ||
          tree_context_menu_open || table_context_menu_open
      )

      list_items << RatatuiRuby::Widgets::ListItem.new(content: line)
    end

    # Teken de buitenrand.
    border_style =
      if tree_context_menu_open
        { fg: settings.theme_item(:window_border) }
      elsif popup_from_menu
        { fg: settings.theme_item(:foreground), modifiers: [:dim] }
      elsif is_tree_visually_active
        { fg: settings.theme_item(:window_border) }
      else
        { fg: settings.theme_item(:foreground), modifiers: [:dim] }
      end

    tree_block = tui.block(
      title: nil,
      title_style: {
        fg: settings.theme_item(
          is_tree_visually_active && !popup_from_menu ? :window_title : :foreground
        ),
        modifiers: popup_from_menu ? [:dim] : []
      },
      border_style: border_style,
      style: { bg: bg_color },
      borders: [:all],
      border_type: settings.corner
    )

    frame.render_widget(tree_block, region)

    title_area = RatatuiRuby::Layout::Rect.new(
      region.x + 2,
      region.y,
      [region.width - 4, 1].max,
      1
    )

    accent_style = tui.style(
      fg: settings.theme_item(:window_shortcut_section),
      modifiers: [:bold]
    )

    text_style =
      if popup_from_menu || %w[menu table].include?(@active_focus.to_s)
        tui.style(fg: settings.theme_item(:window_title), modifiers: [:dim])
      else
        tui.style(fg: settings.theme_item(:window_title))
      end

    label, key = settings.language_string(:tree_title).split(/\s+/, 2)

    title_spans = [
      tui.span(" #{label} ", text_style),
      tui.span("#{key} ", accent_style)
    ]

    formatted_tree_title = RatatuiRuby::Text::Line.new(spans: title_spans)
    frame.render_widget(
      RatatuiRuby::Widgets::Paragraph.new(
        text: formatted_tree_title,
        alignment: :left
      ),
      title_area
    )

    # Binnenregio voor de Tree-lijst.
    orig_rect =
      if region.respond_to?(:area) &&
         region.area.is_a?(RatatuiRuby::Layout::Rect)
        region.area
      else
        region
      end

    inner_region = RatatuiRuby::Layout::Rect.new(
      [orig_rect.x + 1, 0].max,
      [orig_rect.y + 1, 0].max,
      [orig_rect.width - 2, 1].max,
      [orig_rect.height - 2, 1].max
    )

    tree_widget = tui.list(
      items: list_items,
      highlight_symbol: '',
      highlight_style: if tree_overlay_active
                         tui.style(
                           fg: settings.theme_item(:foreground),
                           bg: bg_color,
                           modifiers: tree_context_menu_open ? [] : [:dim]
                         )
                       end,
      style: tui.style(bg: bg_color)
    )

    is_tree_search_active =
      @tree_search_matches && @tree_search_matches.any? &&
      (
        @active_focus == :tree ||
        (@active_focus == :replace_mode && @last_focus == :tree)
      )

    tree_viewport_render_lock =
      if defined?(@tree_viewport_render_lock) &&
         !@tree_viewport_render_lock.nil?
        @tree_viewport_render_lock.to_i
      end

    is_tree_page_navigation_active =
      (defined?(@tree_page_navigation_active) && @tree_page_navigation_active) ||
      (defined?(@tree_mouse_scroll_active) && @tree_mouse_scroll_active)

    if is_tree_search_active ||
       is_tree_page_navigation_active ||
       tree_context_menu_open ||
       !tree_viewport_render_lock.nil?

      visible_height = [inner_region.height.to_i, 1].max
      max_offset = [list_items.length - visible_height, 0].max

      retained_cursor_row =
        if defined?(@tree_search_last_target_index) &&
           @tree_search_last_target_index.to_i == @tree_state.selected.to_i &&
           defined?(@tree_search_cursor_row) &&
           !@tree_search_cursor_row.nil?
          @tree_search_cursor_row.to_i
        end

      viewport_start =
        if !tree_viewport_render_lock.nil?
          tree_viewport_render_lock
        elsif retained_cursor_row
          @tree_state.selected.to_i - retained_cursor_row
        elsif defined?(@search_page_viewport_start) &&
              !@search_page_viewport_start.nil?
          @search_page_viewport_start.to_i
        elsif defined?(@tree_page_viewport_start) &&
              !@tree_page_viewport_start.nil?
          @tree_page_viewport_start.to_i
        elsif @tree_state&.respond_to?(:offset)
          @tree_state.offset.to_i
        else
          0
        end

      viewport_start = [[viewport_start, 0].max, max_offset].min
      visible_items = list_items[viewport_start, visible_height] || []
      @tree_mouse_viewport_start = viewport_start

      search_tree_widget = tui.list(
        items: visible_items,
        highlight_symbol: '',
        style: tui.style(bg: bg_color)
      )

      frame.render_widget(search_tree_widget, inner_region)
      @tree_page_viewport_start = viewport_start
      @search_page_viewport_start = nil
      @tree_viewport_render_lock = nil unless tree_viewport_render_lock.nil?
    else
      frame.render_stateful_widget(tree_widget, inner_region, @tree_state)
      @tree_mouse_viewport_start = (@tree_state&.offset || 0).to_i
    end

    # Scrollbar.
    usable_height = region.respond_to?(:height) ? region.height : region.area.height
    content_height = usable_height - 2
    @tree_visible_height = [content_height, 1].max

    return unless nodes.length > content_height

    scrollbar_style =
      if is_tree_visually_active
        { fg: settings.theme_item(:window_border) }
      else
        { fg: settings.theme_item(:foreground), modifiers: [:dim] }
      end

    scrollbar_widget = tui.scrollbar(
      content_length: nodes.length,
      position: if @tree_mouse_scroll_active
                  max_offset = [nodes.length - @tree_visible_height, 0].max
                  current_offset = (@tree_page_viewport_start || 0).to_i

                  if max_offset > 0
                    (current_offset.to_f / max_offset * (nodes.length - 1)).round
                  else
                    0
                  end
                else
                  (@tree_state&.selected || 0).to_i
                end,
      orientation: :vertical_right,
      thumb_symbol: '┆',
      track_symbol: '│',
      begin_symbol: settings.corner == :rounded ? '╮' : '┐',
      end_symbol: settings.corner == :rounded ? '╯' : '┘',
      thumb_style: tui.style(fg: scrollbar_style),
      track_style: tui.style(fg: scrollbar_style)
    )

    frame.render_widget(scrollbar_widget, region)
  end
end
