# frozen_string_literal: true

# Side-by-side verb comparison exercise. The injected errors exist only in
# the temporary session data; the underlying verb table is never modified.
class RatatuiRubyApp
  private


  # Truncate by terminal display width, not character count, so the ellipsis
  # always occupies the final available cell (one cell inside the panel edge).
  def spot_differences_truncated_text(value, max_width)
    raw = value.to_s
    return '' if raw.empty?

    field = RatinField.new
    field.text = raw
    visual_text = field.visual_layout.map { |item| item[:char] }.join
    clusters = visual_text.grapheme_clusters
    width = [max_width.to_i, 1].max
    return visual_text if Unicode::DisplayWidth.of(visual_text) <= width
    return '…' if width == 1

    available = width - 1
    if field.direction == :rtl
      kept = []
      used_width = 0
      clusters.reverse_each do |cluster|
        cluster_width = Unicode::DisplayWidth.of(cluster)
        break if used_width + cluster_width > available

        kept.unshift(cluster)
        used_width += cluster_width
      end
      "…#{kept.join}"
    else
      kept = []
      used_width = 0
      clusters.each do |cluster|
        cluster_width = Unicode::DisplayWidth.of(cluster)
        break if used_width + cluster_width > available

        kept << cluster
        used_width += cluster_width
      end
      "#{kept.join}…"
    end
  end

  def render_spot_the_differences_view(tui, frame, region)
    settings = AppConfig.settings
    pairs = Array(@spot_differences_pairs)

    if @test_awaiting_difficulty
      frame.render_widget(RatatuiRuby::Widgets::Clear.new, region) if defined?(RatatuiRuby::Widgets::Clear)
      settings_bg = settings.theme_item(:background)
      frame.render_widget(tui.block(style: { bg: settings_bg }, borders: [:none]), region)
      lines = [
        settings.language_string(:study_status_screen_spot_differences),
        "#{pairs.length * 2} #{settings.language_string(:study_status_screen_verbs)}",
        settings.language_string(:study_status_screen_start)
      ]
      render_test_status_screen(tui, frame, region, '⏱︎', lines)
      return
    end

    # Match the Quiz and Multiple Choice result screens. The timer can end
    # the exercise while a pair is still active, so check failure before
    # looking up the current pair.
    if @test_time_was_up_notified == true
      render_test_status_screen(
        tui, frame, region, '✕',
        [settings.language_string(:study_status_screen_spot_differences),
         "#{settings.language_string(:study_status_screen_failed)}!",
         settings.language_string(:study_status_screen_finished)]
      )
      return
    end

    if @test_finished_waiting == true
      render_test_status_screen(
        tui, frame, region, '✓',
        [settings.language_string(:study_status_screen_spot_differences),
         "#{settings.language_string(:study_status_screen_passed)}!",
         settings.language_string(:study_status_screen_finished)]
      )
      return
    end

    pair = pairs[@spot_differences_current_idx.to_i]

    unless pair
      render_test_status_screen(
        tui, frame, region, '✓',
        [settings.language_string(:study_status_screen_spot_differences),
         "#{settings.language_string(:study_status_screen_passed)}!",
         settings.language_string(:study_status_screen_finished)]
      )
      return
    end

    bg = settings.theme_item(:background)
    fg = settings.theme_item(:foreground)
    header_fg = settings.theme_item(:table_header_text)
    is_handwritten = settings.handwritten?(settings.language)
    frame.render_widget(RatatuiRuby::Widgets::Clear.new, region) if defined?(RatatuiRuby::Widgets::Clear)
    frame.render_widget(tui.block(style: { bg: bg }, borders: [:none]), region)

    table = @library&.selected_verb_table
    columns = verb_table_drill_columns(table).reject { |column| %i[infinitive meaning].include?(column[:key]) }
    # Match the deck drill geometry exactly: reserve one outer cell on
    # each side and one cell for the divider before splitting the remainder.
    full_table_width = [region.width - 1, 1].max
    side_padding = 1
    available_width = full_table_width - (side_padding * 2) - 1
    left_column_width = (available_width / 2).floor
    divider_x = region.x + side_padding + left_column_width
    left_width = divider_x - region.x
    right_x = divider_x + 1
    # The right panel ends one cell inside the region's right edge.
    # Do not subtract the outer table-width reserve a second time here.
    # Extend the right row background through the final cell of the region;
    # text itself retains its one-cell right margin below.
    right_width = [region.x + region.width - right_x, 1].max
    @spot_differences_mouse_regions = []

    # Paint alternate rows across the complete two-panel area first,
    # matching the deck drill. Panel content and selection states are drawn on top.
    if settings.alternate_rows_enabled
      visible_row_count = [region.height - 2, 0].max
      visible_row_count.times do |row_index|
        next unless row_index.odd?

        alternate_bg = alternate_table_row_background(bg, fg)
        next unless alternate_bg

        y = region.y + 2 + row_index
        frame.render_widget(
          tui.paragraph(text: ' ' * region.width, style: { bg: alternate_bg }, wrap: false),
          RatatuiRuby::Layout::Rect.new(region.x, y, region.width, 1)
        )
      end
    end

    pair.each_with_index do |side, side_index|
      panel_x = side_index.zero? ? region.x : right_x
      panel_width = side_index.zero? ? left_width : right_width
      verb = side[:verb]
      values = verb_table_drill_values(verb, table, columns)
      meaning_language = table.effective_meaning_language(settings.language)
      meaning = verb.meaning_for(meaning_language).to_s

      # Keep exactly one blank cell between text and each panel boundary.
      header_width = [panel_width - 2, 1].max
      meaning_suffix = meaning.empty? ? '' : " (#{meaning})"
      infinitive = verb.infinitive.to_s
      infinitive_width = Unicode::DisplayWidth.of(RatinField.new.tap { |field| field.text = infinitive }
                                                   .visual_layout.map { |item| item[:char] }.join)
      # Preserve the complete infinitive whenever possible. The meaning may
      # use only the space that remains; don't impose an arbitrary half-width.
      title_budget = [infinitive_width, header_width].min
      title = spot_differences_truncated_text(infinitive, title_budget)
      remaining_width = [header_width - Unicode::DisplayWidth.of(title), 0].max
      meaning_budget = [Unicode::DisplayWidth.of(meaning_suffix), remaining_width].min
      meaning_text = meaning_budget.positive? ? spot_differences_truncated_text(meaning_suffix, meaning_budget) : ''
      passive_header = (@spot_differences_active_side || 0).to_i != side_index
      title_style = tui.style(
        fg: header_fg,
        bg: bg,
        modifiers: passive_header ? [:dim] : []
      )
      meaning_style = tui.style(
        fg: header_fg,
        bg: bg,
        modifiers: passive_header ? [:dim] : []
      )
      header_spans = build_study_handwritten_line(
        tui, title, title_style, is_handwritten
      ).spans
      unless meaning_text.empty?
        header_spans.concat(
          build_study_handwritten_line(tui, meaning_text, meaning_style, is_handwritten).spans
        )
      end
      header_line = RatatuiRuby::Text::Line.new(spans: header_spans)
      frame.render_widget(
        tui.paragraph(
          text: header_line,
          alignment: side_index.zero? ? :right : :left,
          wrap: false
        ),
        RatatuiRuby::Layout::Rect.new(panel_x + 1, region.y, header_width, 1)
      )

      form_rows = columns.filter_map do |column|
        key = column[:key]
        correct_value = values[key].to_s
        next if correct_value.strip.empty?

        displayed_value = key == side[:wrong_key] ? side[:wrong_value].to_s : correct_value
        [key, displayed_value]
      end

      form_rows.each_with_index do |(key, value), row_index|
        y = region.y + 2 + row_index
        next if y >= region.y + region.height

        active_side = (@spot_differences_active_side || 0).to_i == side_index
        # Keep the stored choice marked on either side, including when the
        # user returns to that side to reconsider it.
        selected = @spot_differences_selected &&
                   @spot_differences_selected[side_index] == key
        wrong_selection = @spot_differences_wrong_selections &&
                          @spot_differences_wrong_selections[side_index] == key
        # Keep exactly one cursor visible: on the active side. After both
        # choices are made, the active side remains the side of the second
        # choice, so the cursor stays on the most recently made choice.
        cursor = active_side &&
                 @spot_differences_cursor_keys &&
                 @spot_differences_cursor_keys[side_index] == key
        hovered = !@spot_differences_cursor_frozen &&
                  @spot_differences_mouse_x &&
                  @spot_differences_mouse_y == y &&
                  @spot_differences_mouse_x >= panel_x &&
                  @spot_differences_mouse_x < panel_x + panel_width

        visual_row_index = y - (region.y + 2)
        alternate_bg = if settings.alternate_rows_enabled && visual_row_index.odd?
                         alternate_table_row_background(bg, fg)
                       end
        selected_bg = settings.theme_item(:selected_row_background)
        # The active cursor always uses the normal, undimmed selection
        # background, even after the first side has stored a choice.
        cursor_bg = selected_bg
        passive_side = (@spot_differences_active_side || 0).to_i != side_index
        # The active cursor must remain visually dominant when returning to
        # a side that already has a stored choice. Otherwise that old choice's
        # selected-row styling masks the cursor and makes it appear stuck.
        # Keep the first-choice marker attached to the original side even
        # when the user switches back to that side to undo the choice.
        first_choice = (selected || wrong_selection) &&
                       @spot_differences_first_choice_side == side_index
        cell_bg = if cursor
                    cursor_bg
                  elsif hovered
                    tree_hover_background(alternate_bg || bg, fg)
                  else
                    alternate_bg || bg
                  end
        # Keep the choice text in the normal foreground. Mark the first
        # choice with a monochrome check symbol in the cursor color instead.
        cell_fg = fg
        # Keep both choices fully legible after assessment.
        cell_modifiers = []
        text_modifiers = cell_modifiers.dup
        text_modifiers << :crossed_out if wrong_selection
        text_style = tui.style(
          fg: cell_fg,
          bg: cell_bg,
          modifiers: text_modifiers
        )
        # Use the normal foreground for both choice markers; the cursor row
        # also needs it because its background is cursor_bg.
        marker_fg = (cursor || first_choice) ? fg : cursor_bg
        marker_style = tui.style(fg: marker_fg, bg: cell_bg)
        separator_style = tui.style(fg: cell_fg, bg: cell_bg)
        row_background_style = tui.style(fg: cell_fg, bg: cell_bg)
        frame.render_widget(
          tui.paragraph(text: ' ' * panel_width, style: row_background_style, wrap: false),
          RatatuiRuby::Layout::Rect.new(panel_x, y, panel_width, 1)
        )
        text_width = [panel_width - 2, 1].max
        marker_number = if first_choice
                          "❶"
                        elsif cursor && @spot_differences_second_choice_marker == true
                          "❷"
                        end
        marker_span = marker_number && tui.span(content: marker_number, style: marker_style)
        show_marker = !marker_number.nil?
        text_budget = [text_width - (show_marker ? 2 : 0), 1].max
        text = spot_differences_truncated_text(value, text_budget)
        text_spans = build_study_handwritten_line(
          tui, text, text_style, is_handwritten
        ).spans
        text_spans = if show_marker && side_index.zero?
                       [marker_span, tui.span(content: " ", style: separator_style), *text_spans]
                     elsif show_marker
                       [*text_spans, tui.span(content: " ", style: separator_style), marker_span]
                     else
                       text_spans
                     end
        frame.render_widget(
          tui.paragraph(
            text: [tui.line(spans: text_spans)],
            style: { bg: cell_bg },
            alignment: side_index.zero? ? :right : :left,
            wrap: false
          ),
          RatatuiRuby::Layout::Rect.new(panel_x + 1, y, [panel_width - 2, 1].max, 1)
        )
        @spot_differences_mouse_regions << {
          x: panel_x, y: y, width: panel_width, height: 1,
          side: side_index, key: key
        }
      end
    end

    divider_fg = settings.theme_item(:window_border)
    header_rule_style = tui.style(fg: divider_fg, bg: bg)
    # Match the deck drill: draw one continuous rule across the full region.
    frame.render_widget(
      tui.paragraph(text: '─' * region.width, style: header_rule_style),
      RatatuiRuby::Layout::Rect.new(region.x, region.y + 1, region.width, 1)
    )
    frame.render_widget(
      tui.paragraph(text: '├', style: header_rule_style),
      RatatuiRuby::Layout::Rect.new(region.x - 1, region.y + 1, 1, 1)
    )
    frame.render_widget(
      tui.paragraph(text: '┤', style: header_rule_style),
      RatatuiRuby::Layout::Rect.new(region.x + region.width, region.y + 1, 1, 1)
    )
    top_junction, header_junction, bottom_junction = if @show_table_dividers == true
                                                         ['┬', '┼', '┴']
                                                       else
                                                         ['─', '─', '─']
                                                       end
    junction_style = tui.style(fg: divider_fg, bg: bg)
    [
      [top_junction, region.y - 1],
      [header_junction, region.y + 1],
      [bottom_junction, region.y + region.height]
    ].each do |symbol, y|
      frame.render_widget(
        tui.paragraph(text: symbol, style: junction_style),
        RatatuiRuby::Layout::Rect.new(divider_x, y, 1, 1)
      )
    end

    if @show_table_dividers == true
      region.height.times do |offset|
        y = region.y + offset
        next if y == region.y + 1

        visual_row_index = y - (region.y + 2)
        alternate_bg = if settings.alternate_rows_enabled && visual_row_index >= 0 && visual_row_index.odd?
                         alternate_table_row_background(bg, fg)
                       end
        frame.render_widget(
          tui.paragraph(text: '│', style: tui.style(fg: divider_fg, bg: alternate_bg || bg)),
          RatatuiRuby::Layout::Rect.new(divider_x, y, 1, 1)
        )
      end
    end
  end
end
