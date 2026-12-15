# frozen_string_literal: true

# Table-based active-recall drill for the selected rows of the verb table.
class RatatuiRubyApp
  require_relative '../controllers/concerns/font_style_helper'
  include FontStyleHelper
  private

  def render_verb_table_drill_view(tui, frame, region)
    settings = AppConfig.settings
    rows = Array(@verb_table_drill_rows)
    if @test_finished_waiting == true || rows.empty?
      render_test_status_screen(
        tui, frame, region, '✓',
        [settings.language_string(:study_status_screen_verb_drill),
         settings.language_string(:study_status_screen_exercise_completed),
         settings.language_string(:study_status_screen_finished)]
      )
      return
    end

    bg = settings.theme_item(:background)
    frame.render_widget(RatatuiRuby::Widgets::Clear.new, region) if defined?(RatatuiRuby::Widgets::Clear)
    frame.render_widget(tui.block(style: { bg: bg }, borders: [:none]), region)

    table = @library&.selected_verb_table
    columns = verb_table_drill_columns(table)
    return if columns.empty?

    # The outer study-session border already contains the title.
    # Start the column header on the first inner row, directly below it.
    header_y = region.y
    rule_y = header_y + 1
    data_y = rule_y + 1
    bottom_y = region.y + region.height
    visible_rows = [bottom_y - data_y, 0].max
    @verb_table_drill_visible_rows = visible_rows
    @verb_table_drill_mouse_region = {
      x: region.x,
      y: data_y,
      width: region.width,
      height: visible_rows
    }
    @verb_table_drill_scroll ||= 0
    idx = @verb_table_drill_current_idx.to_i
    if idx < @verb_table_drill_scroll
      @verb_table_drill_scroll = idx
    elsif idx >= @verb_table_drill_scroll + [visible_rows, 1].max
      @verb_table_drill_scroll = idx - [visible_rows, 1].max + 1
    end
    @verb_table_drill_scroll = [[@verb_table_drill_scroll, 0].max, [rows.length - [visible_rows, 1].max, 0].max].min

    widths = verb_table_drill_column_widths(region.width, columns.length)
    # The table's left inset consumes one cell; let the final column fill the matching right inset.
    widths[-1] += 1 unless widths.empty?
    @verb_table_drill_column_regions = []
    x = region.x + 1
    columns.each_with_index do |column, ci|
      @verb_table_drill_column_regions << {
        x: x,
        width: widths[ci],
        key: column[:key]
      }
      left_pad = ci.zero? ? '' : ' '
      right_pad = ci == columns.length - 1 ? '' : ' '
      label_width = [widths[ci] - left_pad.length - right_pad.length, 1].max
      header_style = { fg: settings.theme_item(:table_header_text), bg: bg }
      header_cell = highlighted_table_cell(
        column[:label], label_width, header_style, header_style, nil, false, false, false,
        column[:key] != :infinitive
      )
      header_spans = header_cell.content.spans.dup
      header_spans.unshift(RatatuiRuby::Text::Span.new(content: left_pad)) unless left_pad.empty?
      header_spans << RatatuiRuby::Text::Span.new(content: right_pad) unless right_pad.empty?
      frame.render_widget(tui.paragraph(text: RatatuiRuby::Text::Line.new(spans: header_spans)),
                          RatatuiRuby::Layout::Rect.new(x, header_y, widths[ci], 1))
      x += widths[ci]
      if ci < columns.length - 1
        if @show_table_dividers == true
          frame.render_widget(tui.paragraph(text: '│', style: tui.style(fg: settings.theme_item(:foreground), bg: bg)),
                              RatatuiRuby::Layout::Rect.new(x, header_y, 1, 1))
        end
        x += 1
      end
    end

    # This is the active table, so its separator and junctions use the
    # normal table foreground rather than the dimmed style used for inactive
    # table separators elsewhere.
    divider_style = tui.style(fg: settings.theme_item(:window_border), bg: bg)
    rule_width = region.width
    frame.render_widget(tui.paragraph(text: '─' * rule_width, style: divider_style),
                        RatatuiRuby::Layout::Rect.new(region.x, rule_y, rule_width, 1))

    divider_positions = []
    if @show_table_dividers == true
      divider_x = region.x + 1
      columns.each_with_index do |_column, ci|
        divider_x += widths[ci]
        if ci < columns.length - 1
          divider_positions << divider_x
          divider_x += 1
        end
      end
    end

    visible_rows.times do |screen_row|
      row_index = @verb_table_drill_scroll + screen_row
      verb = rows[row_index]

      y = data_y + screen_row
      selected = !verb.nil? && row_index == idx
      alternate = settings.alternate_rows_enabled && row_index.odd?
      alternate_bg = alternate && respond_to?(:alternate_table_row_background, true) ?
                       alternate_table_row_background(bg, settings.theme_item(:foreground)) : nil
      row_bg = alternate_bg || bg
      row_fg = settings.theme_item(:foreground)
      unless verb
        # Preserve alternating row shading even when a drill slot has no verb data.
        if alternate_bg
          frame.render_widget(
            tui.paragraph(text: ' ' * region.width, style: tui.style(fg: row_fg, bg: alternate_bg)),
            RatatuiRuby::Layout::Rect.new(region.x, y, region.width, 1)
          )
        end
        next
      end

      revealed = Array(@verb_table_drill_revealed && @verb_table_drill_revealed[row_index])
      values = verb_table_drill_values(verb, table, columns)
      prompt_key = verb_table_drill_prompt_key(verb, row_index, settings.study_strategy)
      cursor_key = verb_table_drill_cursor_key(
        verb, row_index, table, columns, revealed, values
      )
      x = region.x + 1
      columns.each_with_index do |column, ci|
        column_key = column[:key]
        visible = revealed.include?(column_key) || column_key == prompt_key
        value = values[column_key].to_s
        left_pad = ci.zero? ? '' : ' '
        right_pad = ci == columns.length - 1 ? '' : ' '
        cell_width = [widths[ci] - left_pad.length - right_pad.length, 1].max
        visible_value = if visible
                          value
                        elsif value.strip.empty?
                          dash_width = Unicode::DisplayWidth.of('—')
                          dash_padding = [cell_width - dash_width, 0].max
                          (' ' * (dash_padding / 2)) + '—' + (' ' * (dash_padding - dash_padding / 2))
                        else
                          ''
                        end
        hover_x = @verb_table_drill_mouse_x
        hover_y = @verb_table_drill_mouse_y
        selected_cell = selected && column_key == cursor_key
        hovered_hidden_cell =
          !selected_cell && !visible && !value.strip.empty? &&
          hover_y == y &&
          hover_x &&
          hover_x >= @verb_table_drill_column_regions[ci][:x] &&
          hover_x < @verb_table_drill_column_regions[ci][:x] + @verb_table_drill_column_regions[ci][:width]
        # Paint the complete row before its cells. This also covers the
      # gaps between columns when vertical dividers are disabled.
      if alternate_bg
        frame.render_widget(
          tui.paragraph(text: ' ' * region.width, style: tui.style(fg: row_fg, bg: alternate_bg)),
          RatatuiRuby::Layout::Rect.new(region.x, y, region.width, 1)
        )
      end

      x = region.x + 1
      columns.each_with_index do |column, ci|
        column_key = column[:key]
        visible = revealed.include?(column_key) || column_key == prompt_key
        value = values[column_key].to_s
        left_pad = ci.zero? ? '' : ' '
        right_pad = ci == columns.length - 1 ? '' : ' '
        cell_width = [widths[ci] - left_pad.length - right_pad.length, 1].max
        visible_value = if visible
                          value
                        elsif value.strip.empty?
                          dash_width = Unicode::DisplayWidth.of('—')
                          dash_padding = [cell_width - dash_width, 0].max
                          (' ' * (dash_padding / 2)) + '—' + (' ' * (dash_padding - dash_padding / 2))
                        else
                          ''
                        end
        hover_x = @verb_table_drill_mouse_x
        hover_y = @verb_table_drill_mouse_y
        selected_cell = selected && column_key == cursor_key
        hovered_hidden_cell =
          !selected_cell && !visible && !value.strip.empty? &&
          hover_y == y &&
          hover_x &&
          hover_x >= @verb_table_drill_column_regions[ci][:x] &&
          hover_x < @verb_table_drill_column_regions[ci][:x] + @verb_table_drill_column_regions[ci][:width]
        cell_bg = if selected_cell
                    settings.theme_item(:selected_row_background)
                  elsif hovered_hidden_cell
                    tree_hover_background(row_bg, row_fg)
                  else
                    row_bg
                  end
        cell_fg = selected_cell ? settings.theme_item(:selected_row_foreground) : row_fg
        cell_style = { fg: cell_fg, bg: cell_bg }
        # Paint the complete cell first. Hidden cells have no text spans, so
        # relying on span backgrounds would only colour the padding spaces.
        frame.render_widget(
          tui.paragraph(text: ' ' * widths[ci], style: tui.style(fg: cell_fg, bg: cell_bg)),
          RatatuiRuby::Layout::Rect.new(x, y, widths[ci], 1)
        )
        cell = highlighted_table_cell(
          visible_value, cell_width, cell_style, cell_style, nil, selected_cell,
          settings.handwritten?(settings.language), false, column_key != :infinitive
        )
        cell_spans = cell.content.spans.dup
        cell_spans.unshift(RatatuiRuby::Text::Span.new(content: left_pad, style: cell_style)) unless left_pad.empty?
        cell_spans << RatatuiRuby::Text::Span.new(content: right_pad, style: cell_style) unless right_pad.empty?
        frame.render_widget(
          tui.paragraph(text: RatatuiRuby::Text::Line.new(spans: cell_spans)),
          RatatuiRuby::Layout::Rect.new(x, y, widths[ci], 1)
        )
        x += widths[ci]
        if ci < columns.length - 1
          x += 1
        end
      end
    end

    # Draw each internal divider as one continuous vertical line through the
    # header, body and outer frame, as in the deck and verb tables.
    border_style = tui.style(fg: settings.theme_item(:window_border), bg: bg)
    divider_positions.each do |divider_x|
      (region.y..region.y + region.height).each do |divider_y|
        frame.render_widget(tui.paragraph(text: '│', style: border_style),
                            RatatuiRuby::Layout::Rect.new(divider_x, divider_y, 1, 1))
      end
      frame.render_widget(tui.paragraph(text: '┼', style: border_style),
                          RatatuiRuby::Layout::Rect.new(divider_x, rule_y, 1, 1))
      frame.render_widget(tui.paragraph(text: '┴', style: border_style),
                          RatatuiRuby::Layout::Rect.new(divider_x, region.y + region.height, 1, 1))
    end
    # Keep column separators continuous; the active-cell highlight is
    # confined to the active answer cell and does not colour the entire row.
    if @show_table_dividers == true
      visible_rows.times do |screen_row|
        row_index = @verb_table_drill_scroll + screen_row
        alternate_row = settings.alternate_rows_enabled && row_index.odd?
        alternate_bg = alternate_row && respond_to?(:alternate_table_row_background, true) ?
                         alternate_table_row_background(bg, settings.theme_item(:foreground)) : nil
        selected_row = row_index == idx
        divider_bg = selected_row ? settings.theme_item(:selected_row_background) : (alternate_bg || bg)
        divider_style = tui.style(fg: settings.theme_item(:window_border), bg: divider_bg)
        y = data_y + screen_row
        divider_positions.each do |divider_x|
          frame.render_widget(tui.paragraph(text: '│', style: divider_style),
                              RatatuiRuby::Layout::Rect.new(divider_x, y, 1, 1))
        end
      end
    end

    left_x = region.x - 1
    right_x = region.x + region.width
    top_y = region.y - 1
    border_bottom_y = region.y + region.height
    top_left = settings.corner == :rounded ? '╭' : '┌'
    top_right = settings.corner == :rounded ? '╮' : '┐'
    bottom_left = settings.corner == :rounded ? '╰' : '└'
    bottom_right = settings.corner == :rounded ? '╯' : '┘'

    frame.render_widget(tui.paragraph(text: '─' * (region.width + 2), style: border_style),
                        RatatuiRuby::Layout::Rect.new(left_x, border_bottom_y, region.width + 2, 1))
    (header_y..bottom_y).each do |y|
      frame.render_widget(tui.paragraph(text: '│', style: border_style),
                          RatatuiRuby::Layout::Rect.new(left_x, y, 1, 1))
      frame.render_widget(tui.paragraph(text: '│', style: border_style),
                          RatatuiRuby::Layout::Rect.new(right_x, y, 1, 1))
    end

    # Draw these junctions after the side rails so the horizontal header
    # separator visibly connects to both sides of the outer frame.
    frame.render_widget(tui.paragraph(text: '├', style: border_style),
                        RatatuiRuby::Layout::Rect.new(left_x, rule_y, 1, 1))
    frame.render_widget(tui.paragraph(text: '┤', style: border_style),
                        RatatuiRuby::Layout::Rect.new(right_x, rule_y, 1, 1))
    [[bottom_left, left_x, border_bottom_y], [bottom_right, right_x, border_bottom_y]].each do |char, x, y|
      frame.render_widget(tui.paragraph(text: char, style: border_style),
                          RatatuiRuby::Layout::Rect.new(x, y, 1, 1))
    end
    divider_positions.each do |divider_x|
      unless @verb_table_drill_title_end_x && divider_x < @verb_table_drill_title_end_x
        frame.render_widget(tui.paragraph(text: '┬', style: border_style),
                            RatatuiRuby::Layout::Rect.new(divider_x, top_y, 1, 1))
      end
      frame.render_widget(tui.paragraph(text: '┼', style: border_style),
                          RatatuiRuby::Layout::Rect.new(divider_x, rule_y, 1, 1))
      frame.render_widget(tui.paragraph(text: '┴', style: border_style),
                          RatatuiRuby::Layout::Rect.new(divider_x, border_bottom_y, 1, 1))
    end
    if @show_table_dividers == true
      divider_x = region.x + 1
      columns.each_with_index do |_column, ci|
        divider_x += widths[ci]
        if ci < columns.length - 1
          [[ '┴', border_bottom_y ]].each do |char, y|
            frame.render_widget(tui.paragraph(text: char, style: border_style),
                                RatatuiRuby::Layout::Rect.new(divider_x, y, 1, 1))
          end
          divider_x += 1
        end
      end
    end
  end


  # Keep the verb prompt direction identical to the regular Drill strategy.
  def verb_table_drill_prompt_key(verb, index, strategy)
    case strategy || :fronts_random
    when :backs_random
      :meaning
    when :alternately_fronts_and_backs_random
      index.even? ? :infinitive : :meaning
    when :everything_random
      verb.respond_to?(:id) && verb.id.to_i.odd? ? :meaning : :infinitive
    else
      :infinitive
    end
  end

  # Return the selected answer cell, preserving explicit mouse/keyboard navigation.
  def verb_table_drill_cursor_key(verb, index, table, columns, revealed, values = nil)
    values ||= verb_table_drill_values(verb, table, columns)
    prompt_key = verb_table_drill_prompt_key(verb, index, AppConfig.settings.study_strategy)
    eligible = columns.filter_map do |column|
      key = column[:key]
      key unless key == :infinitive || key == prompt_key || values[key].to_s.strip.empty?
    end
    cursors = (@verb_table_drill_cursor_keys ||= {})
    current = cursors[index]
    return current if eligible.include?(current)

    cursors[index] = eligible.find { |key| !revealed.include?(key) } || eligible.first
  end

  # The cursor always marks the next populated answer cell that Enter/Space will reveal.
  def verb_table_drill_next_reveal_key(verb, index, table, columns, revealed, values = nil)
    values ||= verb_table_drill_values(verb, table, columns)
    prompt_key = verb_table_drill_prompt_key(verb, index, AppConfig.settings.study_strategy)
    columns.find do |column|
      key = column[:key]
      key != :infinitive && key != prompt_key &&
        !revealed.include?(key) && !values[key].to_s.strip.empty?
    end&.dig(:key)
  end

  def verb_table_drill_columns(table)
    return [] unless table
    template = VerbLanguageTemplates.fetch(table.language)
    fields = if table.custom
               table.form_columns.each_with_index.map { |label, index| { key: "custom_#{index}", label: label } }
             else
               template ? template[:fields] : []
             end
    [{ key: :infinitive, label: template ? template[:infinitive_label] : 'Infinitive' }] +
      fields.map { |field| { key: field[:key].to_s, label: field[:label].to_s } } +
      [{ key: :meaning, label: AppConfig.settings.language_string(:table_header_field4) }]
  end

  def verb_table_drill_values(verb, table, columns)
    values = { infinitive: verb.infinitive.to_s }
    columns.each do |column|
      key = column[:key]
      next if %i[infinitive meaning].include?(key)
      value = verb.forms[key.to_s]
      value = value.values.flatten.join(' · ') if value.is_a?(Hash)
      value = Array(value).join(' · ') if value.is_a?(Array)
      values[key] = value.to_s
    end
    meaning_language = table.effective_meaning_language(AppConfig.settings.language)
    values[:meaning] = verb.meaning_for(meaning_language).to_s
    values
  end

  def verb_table_drill_column_widths(total_width, count)
    usable = [total_width.to_i - 2 - [count - 1, 0].max, count].max
    base, remainder = usable.divmod([count, 1].max)
    Array.new(count) { |index| [base + (index < remainder ? 1 : 0), 1].max }
  end

  def verb_table_drill_cell_text(value, width)
    text = value.to_s
    return '' if text.empty?
    max = [width.to_i, 1].max
    return text if Unicode::DisplayWidth.of(text) <= max
    clusters = text.grapheme_clusters
    output = +''
    clusters.each do |cluster|
      break if Unicode::DisplayWidth.of(output + cluster + '…') > max
      output << cluster
    end
    output + (max > 1 ? '…' : '')
  end
end
