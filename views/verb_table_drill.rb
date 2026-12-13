# frozen_string_literal: true

# Table-based active-recall drill for the selected rows of the verb table.
class RatatuiRubyApp
  private

  def render_verb_table_drill_view(tui, frame, region)
    settings = AppConfig.settings
    rows = Array(@verb_table_drill_rows)
    if @test_finished_waiting == true || rows.empty?
      render_test_status_screen(
        tui, frame, region, '✓',
        [settings.language_string(:study_status_screen_drill),
         settings.language_string(:study_status_screen_exercise_completed),
         settings.language_string(:study_status_screen_finished)]
      )
      return
    end

    bg = settings.theme_item(:background)
    frame.render_widget(RatatuiRuby::Widgets::Clear.new, region) if defined?(RatatuiRuby::Widgets::Clear)
    frame.render_widget(tui.block(style: { bg: bg }, borders: [:none]), region)

    title = settings.language_string(:study_drill_title)
    title_style = tui.style(fg: settings.theme_item(:window_title), bg: bg, modifiers: [:bold])
    frame.render_widget(tui.paragraph(text: title, style: title_style),
                        RatatuiRuby::Layout::Rect.new(region.x + 1, region.y, [region.width - 2, 1].max, 1))

    if @verb_table_drill_direction.nil?
      prompt = settings.language_string(:verb_drill_choose_direction)
      prompt_style = tui.style(fg: settings.theme_item(:studysessions_answer), bg: bg)
      frame.render_widget(tui.paragraph(text: prompt, style: prompt_style),
                          RatatuiRuby::Layout::Rect.new(region.x + 2, region.y + 2, [region.width - 4, 1].max, 1))
      return
    end

    table = @library&.selected_verb_table
    columns = verb_table_drill_columns(table)
    return if columns.empty?

    header_y = region.y + 2
    data_y = header_y + 2
    context_enabled = @test_show_context != false
    bottom_y = context_enabled ? region.y + region.height - 2 : region.y + region.height
    visible_rows = [bottom_y - data_y, 0].max
    @verb_table_drill_visible_rows = visible_rows
    @verb_table_drill_scroll ||= 0
    idx = @verb_table_drill_current_idx.to_i
    if idx < @verb_table_drill_scroll
      @verb_table_drill_scroll = idx
    elsif idx >= @verb_table_drill_scroll + [visible_rows, 1].max
      @verb_table_drill_scroll = idx - [visible_rows, 1].max + 1
    end
    @verb_table_drill_scroll = [[@verb_table_drill_scroll, 0].max, [rows.length - [visible_rows, 1].max, 0].max].min

    widths = verb_table_drill_column_widths(region.width, columns.length)
    x_positions = []
    x = region.x + 1
    columns.each_with_index do |column, ci|
      x_positions << x
      label = verb_table_drill_cell_text(column[:label], widths[ci])
      frame.render_widget(tui.paragraph(text: label, style: tui.style(fg: settings.theme_item(:studysessions_answer), bg: bg)),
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

    divider_style = tui.style(fg: settings.theme_item(:foreground), bg: bg, modifiers: [:dim])
    frame.render_widget(tui.paragraph(text: '─' * [region.width - 2, 1].max, style: divider_style),
                        RatatuiRuby::Layout::Rect.new(region.x + 1, header_y + 1, [region.width - 2, 1].max, 1))

    visible_rows.times do |screen_row|
      row_index = @verb_table_drill_scroll + screen_row
      verb = rows[row_index]
      break unless verb

      y = data_y + screen_row
      selected = row_index == idx
      alternate = settings.alternate_rows_enabled && row_index.odd?
      alternate_bg = alternate && respond_to?(:alternate_table_row_background, true) ?
                       alternate_table_row_background(bg, settings.theme_item(:foreground)) : nil
      row_bg = if selected
                 settings.theme_item(:selected_row_background)
               elsif alternate_bg
                 alternate_bg
               else
                 bg
               end
      row_fg = selected ? settings.theme_item(:selected_row_foreground) : settings.theme_item(:foreground)
      row_style = tui.style(fg: row_fg, bg: row_bg, modifiers: selected ? [:bold] : [])
      revealed = Array(@verb_table_drill_revealed && @verb_table_drill_revealed[row_index])
      values = verb_table_drill_values(verb, table, columns)
      x = region.x + 1
      columns.each_with_index do |column, ci|
        visible_value = revealed.include?(column[:key]) ? values[column[:key]] : ''
        visible_value = values[column[:key]] if column[:key] == @verb_table_drill_direction
        text = verb_table_drill_cell_text(visible_value, widths[ci])
        frame.render_widget(tui.paragraph(text: text, style: row_style),
                            RatatuiRuby::Layout::Rect.new(x, y, widths[ci], 1))
        x += widths[ci]
        if ci < columns.length - 1
          if @show_table_dividers == true
            frame.render_widget(tui.paragraph(text: '│', style: row_style),
                                RatatuiRuby::Layout::Rect.new(x, y, 1, 1))
          end
          x += 1
        end
      end
      if selected
        frame.render_widget(tui.paragraph(text: '›', style: row_style),
                            RatatuiRuby::Layout::Rect.new(region.x, y, 1, 1))
      end
    end

    return unless context_enabled

    context_y = region.y + region.height - 2
    frame.render_widget(tui.paragraph(text: '─' * [region.width - 2, 1].max, style: divider_style),
                        RatatuiRuby::Layout::Rect.new(region.x + 1, context_y, [region.width - 2, 1].max, 1))
    current = rows[idx]
    revealed = Array(@verb_table_drill_revealed && @verb_table_drill_revealed[idx])
    form_columns = columns.reject { |column| %i[infinitive meaning].include?(column[:key]) }
    context = if form_columns.all? { |column| revealed.include?(column[:key]) }
                verb_table_drill_context_text(current, table)
              else
                ''
              end
    label = settings.language_string(:study_context)
    frame.render_widget(tui.paragraph(text: "#{label}#{context}", style: tui.style(fg: settings.theme_item(:studysessions_context), bg: bg)),
                        RatatuiRuby::Layout::Rect.new(region.x + 2, context_y + 1, [region.width - 4, 1].max, 1))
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

  def verb_table_drill_context_text(verb, table)
    return '' unless verb && table
    template = VerbLanguageTemplates.fetch(table.language)
    definitions = if table.custom
                    table.form_columns.each_with_index.map { |label, index| { key: "custom_#{index}", label: label } }
                  else
                    template ? template[:fields] : []
                  end
    definitions.filter_map do |definition|
      conditions = definition[:applies_when]
      applicable = conditions.nil? || conditions.all? do |field_key, expected|
        verb.forms[field_key].to_s == expected.to_s
      end
      next unless applicable
      value = verb.forms[definition[:key]].to_s.strip
      next if value.empty?
      "#{definition[:label]}: #{value}"
    end.join(' · ')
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
