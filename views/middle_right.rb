def draw_middle_right_region(tui, frame, region)
  settings = AppConfig.settings

  popup_is_displayed = (defined?(@active_focus) && @active_focus.to_s == 'popup') ||
                       (defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active?)
  is_statusbar_search = defined?(@search_replace_origin_mode) && @search_replace_origin_mode == :command_mode
  is_command_mode     = (defined?(@active_focus) && @active_focus.to_s == 'command_mode') || defined?(@command_mode_visible) && @command_mode_visible
  table_context_menu_open =
    defined?(@popup) && @popup&.active? &&
    @popup.active_popup[:type] == :context_menu &&
    @popup.active_popup[:context_menu_source] == :table

  table_has_actual_focus =
    table_context_menu_open ||
    (
      (@active_focus.to_s == 'table' ||
       (@active_focus.to_s == 'replace_mode' && @last_focus.to_s == 'table')) &&
      !is_statusbar_search &&
      !popup_is_displayed &&
      !is_command_mode
    )

  menu_is_active = table_has_actual_focus

  colors = table_colors(menu_is_active)
  block = build_table_block(tui, colors, show_close_control: @verb_table_view_active)
  frame.render_widget(block, region)

  # =========================================================================
  # COUPLING FIX: HANDMATIGE TITEL MASKING BOVENOP DE BORDER
  # =========================================================================
  # Bereken de exacte celcoördinaten op de bovenrand van de actieve regio (y = region.y)
  # We schuiven 2 cellen op naar rechts (x + 2) voor de strakke padding look
  title_area = RatatuiRuby::Layout::Rect.new(
    region.x + 1,
    region.y,
    [region.width - 2, 1].max,
    1
  )

  accent_style = if %w[menu tree].include?(@active_focus.to_s)
                   tui.style(fg: settings.theme_item(:window_shortcut_section), modifiers: [:bold])
                 else
                   # Ruststand
                   tui.style(fg: settings.theme_item(:window_shortcut_section), modifiers: [:bold])
                 end

  # Het hoofdwoord "Cards" dimt mee zodra de haken oplichten
  text_style = if %w[menu tree].include?(@active_focus.to_s)
                 tui.style(fg: settings.theme_item(:window_title), modifiers: [:dim])
               else
                 tui.style(fg: settings.theme_item(:window_title))
               end

  # Smeed de spans handmatig samen tot de definitieve titellijn
  if @verb_table_view_active
    table_title = settings.language_string(:verb_table_title)
    title_spans = [
      tui.span(" #{table_title} ", text_style),
      tui.span("] ", accent_style)
    ]
  else
    label, key = AppConfig.settings.language_string(:table_title).split(/\s+/, 2)
    title_spans = [
      tui.span(" #{label} ", text_style),
      tui.span("#{key} ", accent_style)
    ]
  end

  # Render de spans als een Paragraph widget bovenop de rand
  formatted_title = RatatuiRuby::Text::Line.new(spans: title_spans)
  frame.render_widget(RatatuiRuby::Widgets::Paragraph.new(text: formatted_title, alignment: :left), title_area)

  if @verb_table_view_active
    active_verb_table = @library&.selected_verb_table
    @verb_table_close_mouse_region = { x: region.x + region.width - 3, y: region.y, width: 1, height: 1 }
    if active_verb_table
      @verb_table_settings_mouse_region = { x: region.x + region.width - 7, y: region.y, width: 1, height: 1 }
      controls = RatatuiRuby::Text::Line.new(spans: [
        tui.span(' '),
        tui.span('*', tui.style(fg: settings.theme_item(:window_border))),
        tui.span(' | ', tui.style(fg: settings.theme_item(:window_title))),
        tui.span('×', tui.style(fg: settings.theme_item(:window_border))),
        tui.span(' ')
      ])
      controls_area = RatatuiRuby::Layout::Rect.new(region.x + region.width - 8, region.y, 7, 1)
    else
      @verb_table_settings_mouse_region = nil
      controls = RatatuiRuby::Text::Line.new(spans: [
        tui.span(' '),
        tui.span('×', tui.style(fg: settings.theme_item(:window_title))),
        tui.span(' ')
      ])
      controls_area = RatatuiRuby::Layout::Rect.new(region.x + region.width - 4, region.y, 3, 1)
    end
    frame.render_widget(RatatuiRuby::Widgets::Paragraph.new(text: controls, alignment: :left), controls_area)
  else
    @verb_table_close_mouse_region = nil
    @verb_table_settings_mouse_region = nil
    @deck_settings_mouse_region = nil
  end
  # =========================================================================

  # Keep the rest of the original table layout and data rendering unchanged from here on.
  header_region, divider_region, data_region = table_regions(tui, block.inner(region))
  widths = table_column_widths(data_region)
  render_table_header(tui, frame, header_region, widths, colors, settings)
  render_table_divider(tui, frame, divider_region,
                       table_has_actual_focus ? settings.theme_item(:window_border) : settings.theme_item(:foreground))

  render_table_data(
    tui,
    frame,
    data_region,
    widths,
    colors,
    settings,
    region
  )

  bg_color = settings.theme_item(:background)

  style_junction = if (popup_is_displayed && !table_context_menu_open) || is_command_mode
                     { fg: settings.theme_item(:foreground), bg: bg_color, modifiers: [:dim] }
                   else
                     { fg: table_has_actual_focus ? settings.theme_item(:window_border) : settings.theme_item(:foreground), bg: bg_color,
                       modifiers: table_has_actual_focus ? [] : [:dim] }
                   end

  header_divider_y = data_region.y - 1
  frame.render_widget(tui.paragraph(text: '├', style: style_junction),
                      RatatuiRuby::Layout::Rect.new(region.x, header_divider_y, 1, 1))
  frame.render_widget(tui.paragraph(text: '┤', style: style_junction),
                      RatatuiRuby::Layout::Rect.new(region.x + region.width - 1, header_divider_y, 1, 1))

  return unless @show_table_dividers == true

  # DYNAMIC ANKER TRACKING: Bereken exact waar de lijnen kruisen op basis van de echte kolomgrootte!
  sep1_x = data_region.x + 1 + widths[:checkbox] + 1
  if @verb_table_view_active
    all_divider_positions = []
    x = sep1_x
    widths[:content_columns].each do |column_width|
      all_divider_positions << x
      x += widths[:divider] + column_width
    end
    top_divider_positions = all_divider_positions
  else
    sep2_x = sep1_x + widths[:term] + 3
    sep3_x = sep2_x + widths[:context] + 3
    top_divider_positions = [sep2_x, sep3_x]
    all_divider_positions = [sep1_x, sep2_x, sep3_x]
  end

  # Keep the top junctions visible, except where they would overwrite the verb-table title.
  title_end_x = if @verb_table_view_active
                  # Include the trailing ] shortcut in the title's protected area.
                  region.x + 1 + settings.language_string(:verb_table_title).to_s.length + 2
                else
                  nil
                end
  top_divider_positions.each do |div_x|
    next if title_end_x && div_x <= title_end_x

    frame.render_widget(tui.paragraph(text: '┬', style: style_junction),
                        RatatuiRuby::Layout::Rect.new(div_x, region.y, 1, 1))
  end

  all_divider_positions.each do |div_x|
    frame.render_widget(tui.paragraph(text: '┼', style: style_junction),
                        RatatuiRuby::Layout::Rect.new(div_x, header_divider_y, 1, 1))

    frame.render_widget(tui.paragraph(text: '┴', style: style_junction),
                        RatatuiRuby::Layout::Rect.new(div_x, region.y + region.height - 1, 1, 1))
  end
end

def render_permanent_table_dividers(tui, frame, data_region, widths)
  # Verb-table rows render their dividers as styled cells so alternate row
  # backgrounds continue beneath them. A second overlay would erase that fill.
  return if @verb_table_view_active

  popup_menu = defined?(@popup) && @popup&.active? && @popup.active_popup[:type] == :context_menu && @popup.active_popup[:context_menu_source] == :table
  popup = defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active? && !popup_menu
  command = (defined?(@active_focus) && @active_focus.to_s == 'command_mode') || @command_mode_visible
  focused = popup_menu || (((@active_focus.to_s == 'table') || (@active_focus.to_s == 'replace_mode' && @last_focus.to_s == 'table')) && !popup && !command)
  style = { fg: AppConfig.settings.theme_item(focused ? :window_border : :foreground), modifiers: focused ? [] : [:dim] }
  x = data_region.x + 1 + widths[:checkbox] + 1
  [x, x + widths[:term] + 3, x + widths[:term] + widths[:context] + 6].each do |position|
    data_region.height.to_i.times do |offset|
      background = @table_row_backgrounds && @table_row_backgrounds[offset]
      divider_style = style.merge(bg: background || AppConfig.settings.theme_item(:background))
      frame.render_widget(tui.paragraph(text: '│', style: divider_style),
                          RatatuiRuby::Layout::Rect.new(position, data_region.y + offset, 1, 1))
    end
  end
end
def table_colors(active_table)
  settings = AppConfig.settings

  {
    active_table: active_table,
    active_border: settings.theme_item(:window_border),
    active_title: settings.theme_item(:window_title),
    foreground: settings.theme_item(:foreground),
    background: settings.theme_item(:background),
    selected_fg: settings.theme_item(:selected_row_foreground),
    selected_bg: settings.theme_item(:selected_row_background),
    search_fg: settings.theme_item(:background),
    search_bg: settings.theme_item(:search_results_background),
    header: settings.theme_item(:studysessions_answer)
  }
end

def build_table_block(tui, colors, show_close_control: false)
  settings = AppConfig.settings

  table_context_menu_open =
    defined?(@popup) && @popup&.active? &&
    @popup.active_popup[:type] == :context_menu &&
    @popup.active_popup[:context_menu_source] == :table

  popup_from_menu = defined?(@active_focus) && @active_focus == :popup &&
                    defined?(@menu_origin_focus) && !@menu_origin_focus.nil? &&
                    !table_context_menu_open

  border_style = if popup_from_menu
                   { fg: settings.theme_item(:foreground), modifiers: [:dim] }
                 elsif colors[:active_table]
                   { fg: colors[:active_border] }
                 else
                   { fg: settings.theme_item(:foreground), modifiers: [:dim] }
                 end

  titles = []

  RatatuiRuby::Widgets::Block.new(
    title: nil,
    titles: titles,
    border_style: border_style,
    style: { bg: settings.theme_item(:background) },
    borders: [:all],
    border_type: settings.corner
  )
end

def table_regions(tui, interior)
  tui.layout_split(
    interior,
    direction: :vertical,
    constraints: [
      tui.constraint(:length, 1),
      tui.constraint(:length, 1),
      tui.constraint(:min, 1)
    ]
  )
end

def table_column_widths(data_region)
  checkbox = 5
  div_w = 3
  if @verb_table_view_active
    table = @library&.selected_verb_table
    template = table && VerbLanguageTemplates.fetch(table.language)
    field_count = table&.custom ? table.form_columns.length : (template ? template[:fields].length : 1)
    count = field_count + 2

    # Keep the complete column grid inside narrow terminals. The old minimum
    # width of one cell per column could still make the table wider than its
    # viewport, so the final header was clipped by the table widget before
    # its own ellipsis logic could run.
    minimum_with_wide_dividers = checkbox + (count * (div_w + 1)) + 3
    div_w = 1 if data_region.width < minimum_with_wide_dividers
    # Keep at least one blank cell between the final header and the
    # table's right border, even when the terminal is very narrow.
    last_padding = [3, [data_region.width - checkbox - (count * (div_w + 1)), 1].max].min
    checkbox = [checkbox, [data_region.width - (count * (div_w + 1)) - last_padding, 1].max].min

    # Keep the entire verb-table grid one terminal cell narrower than its
    # viewport. This reserves a real gap before the pane's right border;
    # padding inside the final cell alone is not sufficient.
    available = [data_region.width - 1 - checkbox - (div_w * count) - last_padding, count].max
    base, remainder = available.divmod(count)
    content_widths = Array.new(count, base)
    remainder.times { |index| content_widths[index] += 1 }
    return { checkbox: checkbox, divider: div_w, last_padding: last_padding,
             term: content_widths.first, forms: content_widths[1...-1],
             meaning: content_widths.last, content_columns: content_widths }
  end
  total_net = data_region.width - checkbox - (div_w * 3)
  equal_width, remainder = total_net.divmod(3)
  { checkbox: checkbox, term: [equal_width, 12].max, context: [equal_width, 12].max,
    meaning: [equal_width + remainder, 12].max, divider: div_w }
end
def truncate_table_header(text, max_width)
  value = text.to_s
  width = [max_width.to_i, 0].max
  return value if Unicode::DisplayWidth.of(value) <= width
  return '' if width.zero?
  return '…' if width == 1

  result = +''
  used_width = 0
  value.grapheme_clusters.each do |cluster|
    cluster_width = Unicode::DisplayWidth.of(cluster)
    break if used_width + cluster_width + 1 > width

    result << cluster
    used_width += cluster_width
  end
  result + '…'
end

def render_table_header(tui, frame, region, widths, colors, settings)
  return render_verb_table_header(tui, frame, region, widths, colors, settings) if @verb_table_view_active
  @table_header_mouse_region = {
    x: region.x,
    y: region.y,
    width: region.width,
    height: region.height
  }

  headers = if @verb_table_view_active
              verb_table = @library&.selected_verb_table
              template = verb_table && VerbLanguageTemplates.fetch(verb_table.language)
              [
                settings.language_string(:table_header_field1).to_s,
                template ? template[:infinitive_label] : 'Infinitive',
                template ? template[:fields].map { |definition| definition[:label] }.join(' · ') : 'Principal forms',
                settings.language_string(:table_header_field4).to_s
              ]
            else
              [
                settings.language_string(:table_header_field1).to_s,
                settings.language_string(:table_header_field2).to_s,
                settings.language_string(:table_header_field3).to_s,
                settings.language_string(:table_header_field4).to_s
              ]
            end
  triangle = @current_sort_dir == :asc ? '▲' : '▼'
  divider_indicator = @current_sort_dir == :asc ? '╿' : '╽'
  dividers_on = (@show_table_dividers == true)

  is_popup_active = defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active?
  is_command_mode   = (defined?(@active_focus) && @active_focus.to_s == 'command_mode') || defined?(@command_mode_visible) && @command_mode_visible
  table_has_actual_focus = ((@active_focus.to_s == 'table') ||
                           (@active_focus.to_s == 'replace_mode' && @last_focus.to_s == 'table')) &&
                           !is_popup_active && !is_command_mode
  divider_style = tui.style(
    fg: table_has_actual_focus ? settings.theme_item(:window_border) : settings.theme_item(:foreground),
    modifiers: []
  )

  cells = headers.each_with_index.map do |header, index|
    sort_keys = %i[study term context meaning]

    is_sorted_col =
      @sort_indicator_visible == true &&
      @current_sort_col == sort_keys[index]

    make_cell = lambda do |prefix, header_text, suffix = '', cell_width|
      spans = []
      prefix_width = Unicode::DisplayWidth.of(prefix) + (prefix.empty? ? 0 : 1)
      suffix_width = suffix.empty? ? 0 : Unicode::DisplayWidth.of(suffix) + (suffix.start_with?(' ') ? 0 : 1)
      visible_header = truncate_table_header(header_text, cell_width.to_i - prefix_width - suffix_width)

      unless prefix.empty?
        prefix_is_dimmed =
          ['│', '┆'].include?(prefix) ||
          prefix == triangle

        spans << tui.text_span(
          content: prefix,
          style: prefix_is_dimmed ? divider_style : nil
        )

        spans << tui.text_span(
          content: ' '
        )
      end

      spans << tui.text_span(
        content: visible_header
      )

      unless suffix.empty?
        # CHIRURGISCHE UITLIJNINGS-LINK
        # If the suffix contains manual padding (starts with a space),
        # slaan we de standaard enkele spatie-padding over om layout clipping te vermijden!
        unless suffix.start_with?(' ')
          spans << tui.text_span(
            content: ' '
          )
        end

        suffix_is_dimmed =
          suffix.include?('┆') ||
          suffix.include?(triangle)

        spans << tui.text_span(
          content: suffix,
          style: suffix_is_dimmed ? divider_style : nil
        )
      end

      tui.table_cell(
        content: tui.text_line(spans: spans)
      )
    end

    if dividers_on
      sort_visible = @sort_indicator_visible == true

      prefix =
        if index.positive?
          if index == 1 && sort_visible && @current_sort_col == :study then divider_indicator
          elsif index == 2 && sort_visible && @current_sort_col == :term then divider_indicator
          elsif index == 3 && sort_visible && @current_sort_col == :context then divider_indicator
          else '│'
          end
        else
          ''
        end

      header_text = header
      suffix = ''

      cell_widths = [widths[:checkbox] + (dividers_on ? 2 : 3),
                      widths[:term] + 3, widths[:context] + 3, widths[:meaning] + 3]
      make_cell.call(
        prefix,
        index == 0 ? " #{header_text}" : header_text,
        suffix,
        cell_widths[index]
      )
    else
      cell_widths = [widths[:checkbox] + 3, widths[:term] + 3, widths[:context] + 3, widths[:meaning] + 3]
      make_cell.call(
        '',
        " #{header}",
        is_sorted_col ? triangle : '',
        cell_widths[index]
      )
    end
  end

  title_style =
    if colors[:active_table]
      {
        fg: settings.theme_item(:table_header_text),
        modifiers: []
      }
    else
      {
        fg: settings.theme_item(:table_header_text),
        modifiers: %i[dim]
      }
    end

  study_width = widths[:checkbox] + (dividers_on ? 2 : 3)

  table = tui.table(
    rows: [tui.row(cells: cells, style: title_style)],
    widths: [
      tui.constraint(:length, study_width),
      tui.constraint(:length, widths[:term] + 3),
      tui.constraint(:length, widths[:context] + 3),
      tui.constraint(:length, widths[:meaning] + 3) # FIX: Spacing pariteit voor Meaning!
    ],
    column_spacing: 0,
    highlight_symbol: '',
    highlight_spacing: :never
  )
  frame.render_widget(table, region)

  return unless dividers_on && @sort_indicator_visible == true && @current_sort_col == :meaning

  # Bereken de exacte x-coördinaat van de absolute rechtervensterrand
  rechter_border_x = region.x + region.width

  # We ankeren de y-as strak op de header-regel (region.y)
  indicator_area = RatatuiRuby::Layout::Rect.new(rechter_border_x, region.y, 1, 1)

  # Gebruik de actieve divider_style (fg van de actieve/gedimde border)
  indicator_widget = tui.paragraph(text: divider_indicator, style: divider_style)

  # Draw the character over the border with the highest priority.
  frame.render_widget(indicator_widget, indicator_area)
end
def render_verb_table_header(tui, frame, region, widths, colors, settings)
  @table_header_mouse_region = { x: region.x, y: region.y, width: region.width, height: region.height }
  table = @library&.selected_verb_table
  template = table && VerbLanguageTemplates.fetch(table.language)
  headers = [settings.language_string(:table_header_field1).to_s,
             (template ? template[:infinitive_label] : 'Infinitive')] +
            (table&.custom ? table.form_columns : (template ? template[:fields].map { |field| field[:label] } : ['Form'])) +
            [settings.language_string(:table_header_field4).to_s]
  # De taal blijft nodig voor taalspecifieke RTL-kopweergave.
  active_header_language = table&.language || settings.language
  # Kolomkoppen blijven altijd in het normale lettertype; de handwritten-optie
  # geldt alleen voor de inhoud van tabelrijen.
  handwritten_headers = false
  header_line = lambda do |text, cell_width, force_rtl_visual: false, suffix: '', trailing_padding: false|
    # Reserve room for the sort marker and an explicit blank at the end of the
    # final header cell before truncating. The blank must be part of the content:
    # relying only on the table cell's unused width can still let text touch
    # the outer border when the widget clips the cell.
    suffix_width = suffix.empty? ? 0 : Unicode::DisplayWidth.of(suffix) + 1
    trailing_width = trailing_padding ? 1 : 0
    header_width = [cell_width.to_i - suffix_width - trailing_width, 0].max

    # Apply FriBidi before rendering; the table itself is laid out LTR.
    # Column six's Hebrew label contains Hebrew text followed by a parenthetical
    # qualifier. Force FriBidi's base direction for that one header only.
    logical_text = truncate_table_header(text, header_width)
    header_field = force_rtl_visual ? RatinField.new(direction: :rtl) : RatinField.new
    header_field.text = logical_text
    visual_text = header_field.visual_layout.map { |item| item[:char] }.join
    line = build_study_handwritten_line(tui, visual_text, {}, handwritten_headers)

    header_spans = if force_rtl_visual
                     # Keep the visual-order text isolated, but do not add alignment padding.
                     [RatatuiRuby::Text::Span.new(content: "\u2066"),
                      *line.spans,
                      RatatuiRuby::Text::Span.new(content: "\u2069")]
                   elsif header_field.direction == :rtl
                     # Align the visual-order RTL run within the space left by the marker.
                     padding = [header_width - Unicode::DisplayWidth.of(visual_text), 0].max
                     [RatatuiRuby::Text::Span.new(content: ' ' * padding),
                      RatatuiRuby::Text::Span.new(content: "\u2066"),
                      *line.spans,
                      RatatuiRuby::Text::Span.new(content: "\u2069")]
                   else
                     line.spans.dup
                   end

    unless suffix.empty?
      header_spans << RatatuiRuby::Text::Span.new(content: ' ')
      header_spans << RatatuiRuby::Text::Span.new(content: suffix)
    end
    header_spans << RatatuiRuby::Text::Span.new(content: ' ') if trailing_padding

    RatatuiRuby::Text::Line.new(spans: header_spans)
  end
  dividers_on = @show_table_dividers == true
  popup = defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active?
  command = (defined?(@active_focus) && @active_focus.to_s == 'command_mode') || @command_mode_visible
  focused = ((@active_focus.to_s == 'table') || (@active_focus.to_s == 'replace_mode' && @last_focus.to_s == 'table')) && !popup && !command
  divider_style = tui.style(fg: focused ? settings.theme_item(:window_border) : settings.theme_item(:foreground), modifiers: [])
  triangle = @current_sort_dir == :asc ? '▲' : '▼'
  divider_indicator = @current_sort_dir == :asc ? '╿' : '╽'

  # In the verb table, place the sort marker on the divider immediately
  # to the right of the sorted column, matching the deck table convention.
  study_suffix = !dividers_on && @sort_indicator_visible == true && @current_sort_col == :study ? triangle : ''
  cells = [tui.table_cell(content: header_line.call(headers.first, widths[:checkbox], suffix: study_suffix))]

  headers.drop(1).each_with_index do |header, offset|
    index = offset + 1
    previous_sort_key = if index == 1
                          :study
                        elsif index == 2
                          :infinitive
                        else
                          template ? template[:fields][index - 3][:key].to_sym : :context
                        end
    divider_marker = dividers_on && @sort_indicator_visible == true && @current_sort_col == previous_sort_key
    divider_text = if dividers_on
                     if widths[:divider].to_i <= 1
                       divider_marker ? divider_indicator : '│'
                     else
                       divider_marker ? " #{divider_indicator} " : ' │ '
                     end
                   else
                     ' ' * widths[:divider]
                   end
    cells << tui.table_cell(content: tui.text_line(spans: [
      tui.text_span(content: divider_text, style: divider_style)
    ]))

    sort_key = if index == 1
                 :infinitive
               elsif index == headers.length - 1
                 :meaning
               else
                 (template ? template[:fields][index - 2][:key].to_sym : :context)
               end
    # Header markers are only used without column dividers. With dividers
    # enabled, the marker belongs on the divider to the right of the sorted
    # column (or on the outer right edge for the final column).
    # Determine the final header from the actual header list, not the
    # calculated content-width array. The Russian template has ten sortable
    # columns; its tenth (Meaning) header must receive the same suffix as the
    # deck table when dividers are disabled.
    is_last_column = index == headers.length - 1
    show_header_marker = !dividers_on &&
                         @sort_indicator_visible == true &&
                         @current_sort_col == sort_key
    cell_width = widths[:content_columns][offset] + (is_last_column ? widths[:last_padding].to_i : 0)
    # The final cell includes the reserved right-side padding in its widget
    # width. Do not let the header text consume that padding: keep one blank
    # terminal cell between the text (and optional sort marker) and the border.
    force_rtl_visual = active_header_language.to_s == 'he' && index == 5
    cells << tui.table_cell(content: header_line.call(
      header, cell_width,
      force_rtl_visual: force_rtl_visual,
      suffix: show_header_marker ? triangle : '',
      trailing_padding: is_last_column
    ))
  end

  title_style = { fg: settings.theme_item(:table_header_text), modifiers: colors[:active_table] ? [] : [:dim] }
  constraints = [tui.constraint(:length, widths[:checkbox])]
  widths[:content_columns].each_with_index do |width, index|
    constraints << tui.constraint(:length, widths[:divider])
    extra_padding = index == widths[:content_columns].length - 1 ? widths[:last_padding].to_i : 0
    constraints << tui.constraint(:length, width + extra_padding)
  end

  frame.render_widget(tui.table(rows: [tui.row(cells: cells, style: title_style)], widths: constraints,
                                column_spacing: 0, highlight_symbol: ' ', highlight_spacing: :always), region)

  return unless dividers_on && @sort_indicator_visible == true && @current_sort_col == :meaning

  # The final column has no internal divider after it; use the outer edge as
  # its divider marker, never the column header.
  right_border_x = region.x + region.width
  indicator_area = RatatuiRuby::Layout::Rect.new(right_border_x, region.y, 1, 1)
  frame.render_widget(tui.paragraph(text: divider_indicator, style: divider_style), indicator_area)
end

def render_table_divider(tui, frame, region, color)
  table_context_menu_open =
    defined?(@popup) && @popup&.active? &&
    @popup.active_popup[:type] == :context_menu &&
    @popup.active_popup[:context_menu_source] == :table

  is_popup_active = defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active? && !table_context_menu_open
  table_has_focus = table_context_menu_open ||
                    (((@active_focus.to_s == 'table') ||
                      (@active_focus.to_s == 'replace_mode' && @last_focus.to_s == 'table')) &&
                     !is_popup_active)
  divider_modifiers = table_has_focus ? [] : [:dim]

  frame.render_widget(
    tui.paragraph(text: '─' * region.width, style: { fg: color, modifiers: divider_modifiers }),
    region
  )
end
def render_table_data(tui, frame, data_region, widths, colors, settings, outer_region)
  @table_panel_mouse_region = {
    x: outer_region.x,
    y: outer_region.y,
    width: outer_region.width,
    height: outer_region.height
  }

  @table_rows_mouse_region = {
    x: data_region.x,
    y: data_region.y,
    width: data_region.width,
    height: data_region.height
  }

  @table_column_widths = widths
  cards = active_cards_for_table
  has_search = @search_matches && @search_matches.any?
  table_popup_active = defined?(@popup) && @popup &&
                       @popup.respond_to?(:active?) && @popup.active?
  table_context_menu_open = table_popup_active &&
                            @popup.active_popup[:type] == :context_menu &&
                            @popup.active_popup[:context_menu_source] == :table
  visually_active = table_context_menu_open ||
                    (!table_popup_active &&
                     (@active_focus == :table ||
                      (@active_focus == :replace_mode && @last_focus == :table)))
  search_regex = table_search_regex(has_search)
  viewport = table_viewport(cards.length, data_region.height.to_i, has_search)

  visible_cards = cards[viewport[:offset], viewport[:page_size]] || []

  table_rows = build_table_rows(
    tui,
    visible_cards,
    viewport[:offset],
    widths,
    colors,
    settings,
    search_regex,
    visually_active
  )

  if settings.alternate_rows_enabled && alternate_table_rows_allowed?
    missing_rows = viewport[:page_size] - visible_cards.length

    missing_rows.times do |index|
      absolute_index = viewport[:offset] + visible_cards.length + index

      alternate_background = (if absolute_index.odd?
                                alternate_table_row_background(colors[:background],
                                                               colors[:foreground])
                              end)

      row_style = alternate_background ? { bg: alternate_background } : {}
      @table_row_backgrounds << (row_style[:bg] || colors[:background])
      divider = @show_table_dividers == true ? ' │ ' : '   '

      if @verb_table_view_active
        cells = [RatatuiRuby::Widgets::Cell.new(content: ' ' * widths[:checkbox].to_i)]
        widths[:content_columns].each_with_index do |width, column_index|
          cells << RatatuiRuby::Widgets::Cell.new(content: divider)
          extra_padding = column_index == widths[:content_columns].length - 1 ? widths[:last_padding].to_i : 0
          cells << RatatuiRuby::Widgets::Cell.new(content: ' ' * (width.to_i + extra_padding))
        end
      else
        cells = [widths[:checkbox], widths[:divider], widths[:term], widths[:divider],
                 widths[:context], widths[:divider], widths[:meaning] + 3].each_with_index.map do |width, cell_index|
          content = cell_index.odd? ? divider : ' ' * width.to_i
          RatatuiRuby::Widgets::Cell.new(content: content)
        end
      end

      table_rows << tui.row(cells: cells, style: row_style)
    end
  end

  table_region, scrollbar_region =
    split_table_content_region(data_region, outer_region)

  # Paint each complete row before the table widget. Cell/span backgrounds do not
  # reliably cover unused cell padding, so this fills the gaps across the row.
  @table_row_backgrounds.each_with_index do |row_background, screen_row|
    next unless row_background

    frame.render_widget(
      tui.paragraph(text: ' ' * table_region.width,
                    style: { fg: colors[:foreground], bg: row_background }),
      RatatuiRuby::Layout::Rect.new(table_region.x, table_region.y + screen_row, table_region.width, 1)
    )
  end

  render_table_widget(tui, frame, table_region, widths, table_rows)
  render_permanent_table_dividers(tui, frame, table_region, widths) if @show_table_dividers == true

  render_table_scrollbar(
    tui,
    frame,
    scrollbar_region,
    cards.length,
    colors,
    visually_active
  )
end

def split_table_content_region(data_region, outer_region)
  scrollbar_region = RatatuiRuby::Layout::Rect.new(
    outer_region.x,
    data_region.y - 1,
    outer_region.width,
    data_region.height + 2
  )

  [data_region, scrollbar_region]
end

def active_cards_for_table
  if @verb_table_view_active
    table = @library&.selected_verb_table
    verbs = Array(table&.verbs).dup
    sort_key = @current_sort_col
    sort_method = case sort_key
                  when :study then ->(verb) { verb.study ? 0 : 1 }
                  when :term then ->(verb) { verb.term.to_s.downcase }
                  when :infinitive then ->(verb) { verb.infinitive.to_s.downcase }
                  when :context then ->(verb) { verb.context.to_s.downcase }
                  when :meaning
                    ->(verb) { (verb.respond_to?(:meaning_for) ? verb.meaning_for(@library&.selected_verb_table&.meaning_language || AppConfig.settings.language) : verb.meaning).to_s.downcase }
                  when :none, nil then nil
                  else ->(verb) { verb.forms[sort_key.to_s].to_s.downcase }
                  end
    if sort_method
      verbs = verbs.sort_by(&sort_method)
      verbs.reverse! if @current_sort_dir == :desc
    end
    return verbs
  end

  return active_cards if respond_to?(:active_cards, true)

  nodes = @tree&.respond_to?(:visible_nodes) ? @tree.visible_nodes : []
  node = nodes[@tree_state&.selected || 0]
  node && node[:type] == :deck && node[:object] ? (node[:object].cards || []) : []
end

def alternate_table_rows_allowed?
  return true if @verb_table_view_active

  nodes = @tree&.respond_to?(:visible_nodes) ? @tree.visible_nodes : []
  selected_node = nodes[@tree_state&.selected || 0]

  selected_node&.dig(:type) == :deck
end

def table_search_regex(has_search)
  query = @last_search_query.to_s
  return reset_table_search_regex unless has_search && !query.empty?

  folding = @table_folding == true

  signature = [
    @last_search_query,
    @last_case_sensitive == true,
    @last_regex == true,
    folding
  ]

  return @table_search_regex_cache if @table_search_regex_signature == signature

  @table_search_regex_signature = signature
  @table_search_regex_cache = build_table_search_regex(query, folding)
end

def build_table_search_regex(query, folding = false)
  flags = @last_case_sensitive ? 0 : Regexp::IGNORECASE

  pattern = if @last_regex
              query
            else
              build_script_insensitive_regex(query, @last_case_sensitive == true, folding)
            end

  build_user_regex("(#{pattern})", flags)
rescue RegexpError
  nil
end

def reset_table_search_regex
  @table_search_regex_signature = nil
  @table_search_regex_cache = nil
end

def table_viewport(total_rows, page_size, has_search)
  page_size = [page_size.to_i, 1].max
  max_offset = [total_rows - page_size, 0].max
  selected = @table_state&.respond_to?(:selected) ? (@table_state.selected || 0).to_i : 0
  selected = [[selected, 0].max, [total_rows - 1, 0].max].min if total_rows.positive?

  offset = current_table_viewport_offset(has_search)
  offset = [[offset, 0].max, max_offset].min

  if !@table_mouse_scroll_active && total_rows.positive?
    offset = keep_table_cursor_visible(selected, offset, page_size, max_offset)
  end

  @table_viewport_offset = offset
  @normal_page_viewport_start = offset unless has_search
  @search_page_viewport_start = offset if has_search
  @table_visible_height = page_size

  { offset: offset, page_size: page_size, selected: selected }
end

def current_table_viewport_offset(has_search)
  return @table_viewport_offset.to_i if defined?(@table_viewport_offset) && !@table_viewport_offset.nil?
  if has_search && defined?(@search_page_viewport_start) && !@search_page_viewport_start.nil?
    return @search_page_viewport_start.to_i
  end
  if !has_search && defined?(@normal_page_viewport_start) && !@normal_page_viewport_start.nil?
    return @normal_page_viewport_start.to_i
  end

  @table_state&.respond_to?(:offset) ? @table_state.offset.to_i : 0
end

def keep_table_cursor_visible(selected, offset, page_size, max_offset)
  offset = selected if selected < offset
  offset = selected - page_size + 1 if selected >= offset + page_size
  [[offset, 0].max, max_offset].min
end

def build_table_rows(tui, cards, offset, widths, colors, settings, search_regex, visually_active)
  selected = if @table_state&.respond_to?(:selected)
               (@table_state.selected || 0).to_i
             else
               0
             end

  popup_is_displayed = (defined?(@active_focus) && @active_focus.to_s == 'popup') ||
                       (defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active?)

  selected_rows = @selected_table_rows || []
  @table_row_backgrounds = []

  lookup =
    if selected_rows.length > 16
      selected_rows.each_with_object({}) do |row, result|
        result[row] = true
      end
    end

  # UNIVERSELE MEMORY GATEWAY:
  # Vraag live de handgeschreven status op van de actieve taal-omgeving.
  active_verb_table = @verb_table_view_active ? @library&.selected_verb_table : nil
  active_lang = active_verb_table ? active_verb_table.language : (AppConfig.settings.language || :ru)
  is_handwritten = AppConfig.settings.handwritten?(active_lang)

  cards.each_with_index.map do |card, screen_index|
    absolute_index = offset + screen_index
    table_context_menu_open =
      defined?(@popup) && @popup&.active? &&
      @popup.active_popup[:type] == :context_menu &&
      @popup.active_popup[:context_menu_source] == :table

    hide_table_cursor = %i[menu popup].include?(@active_focus) ||
                        (defined?(@popup) && @popup&.active?)
    selected_row = (table_context_menu_open || !hide_table_cursor) &&
                   selected == absolute_index

    single_card_move =
      @table_move_dragging && @table_move_drag_start_index &&
      selected_rows.length == 1 &&
      selected_rows.first == @table_move_drag_start_index

    # A context menu shows the target row as the cursor; hide the bulk-selection
    # marker while the menu is open, matching the Tree panel behavior.
    marked_row = (!table_context_menu_open || selected_rows.length > 1) &&
                 !@table_single_drag_pending && !single_card_move &&
                 (lookup ? lookup.key?(absolute_index) : selected_rows.include?(absolute_index))
    alternate_background = if settings.alternate_rows_enabled &&
                              alternate_table_rows_allowed? &&
                              absolute_index.odd?
                             alternate_table_row_background(colors[:background], colors[:foreground])
                           end

    mouse_region = @table_rows_mouse_region

    hovered_row =
      !popup_is_displayed &&
      !table_context_menu_open &&
      @active_focus.to_s != 'command_mode' &&
      !@command_mode_visible &&
      @mouse_hover_active &&
      mouse_region &&
      @mouse_x &&
      @mouse_y &&
      @mouse_x >= mouse_region[:x] &&
      @mouse_x < mouse_region[:x] + mouse_region[:width] &&
      @mouse_y == mouse_region[:y] + screen_index

    row_style = table_row_style(
      selected_row,
      visually_active,
      colors,
      alternate_background,
      hovered_row
    )
    @table_row_backgrounds << (row_style[:bg] || colors[:background])

    is_popup_active = defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active?
    is_command_mode = defined?(@active_focus) && @active_focus == :command_mode
    is_statusbar_search = defined?(@search_replace_origin_mode) && @search_replace_origin_mode == :command_mode

    overlay_origin_is_table =
      if is_command_mode
        defined?(@cockpit_panel_anchor) && @cockpit_panel_anchor == :table
      else
        (defined?(@focus_before_help) && @focus_before_help == :table) ||
          (defined?(@last_focus) && @last_focus == :table) ||
          (defined?(@menu_origin_focus) && @menu_origin_focus == :table)
      end

    is_overlay_from_here =
      (is_popup_active || is_command_mode || is_statusbar_search) &&
      overlay_origin_is_table

    cell_style =
      if table_context_menu_open && selected_row
        { fg: colors[:selected_fg], modifiers: [] }
      elsif selected_row && is_overlay_from_here
        { fg: colors[:selected_row_foreground], modifiers: visually_active ? [] : [:dim] }
      elsif visually_active && selected_row
        { fg: colors[:selected_fg], modifiers: [] }
      elsif visually_active
        { fg: colors[:foreground], modifiers: [] }
      else
        { fg: colors[:foreground], modifiers: [:dim] }
      end

    # Cell styles override row styles in Ratatui. Carry the row background
    # into every cell so alternate-row fills continue behind text and dividers.
    cell_style[:bg] = row_style[:bg] if row_style.key?(:bg)

    highlight_style = { fg: colors[:search_fg], bg: colors[:search_bg], modifiers: [] }

    # Sluis de universele boolean 3x door voor alle kolommen!
    cells = build_table_cells(
      card, widths, cell_style, highlight_style, search_regex, marked_row, settings, selected_row,
      is_handwritten, is_handwritten, is_handwritten # RECHTSTREEKSE SCHONE REEKS!
    )

    tui.row(cells: cells, style: row_style)
  end
end

def build_table_cells(card, widths, row_style, highlight_style, search_regex, marked_row, settings, selected_row,
                      term_hw, context_hw, meaning_hw)
  indicator = marked_row ? '▍' : ' '
  active_marker_config = settings.marker_symbol
  pure_symbol = active_marker_config.is_a?(Hash) ? active_marker_config[:symbol] : active_marker_config

  checkbox = "[#{card.study ? pure_symbol : ' '}]"

  is_popup_active   = defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active?
  is_command_mode   = (defined?(@active_focus) && @active_focus.to_s == 'command_mode') || defined?(@command_mode_visible) && @command_mode_visible
  table_context_menu_open =
    defined?(@popup) && @popup&.active? &&
    @popup.active_popup[:type] == :context_menu &&
    @popup.active_popup[:context_menu_source] == :table

  table_has_focus = table_context_menu_open ||
                    (((@active_focus.to_s == 'table') ||
                      (@active_focus.to_s == 'replace_mode' && @last_focus.to_s == 'table')) &&
                     !is_popup_active && !is_command_mode)

  make_divider_line = lambda do
    if @show_table_dividers == true
      bar_modifiers = selected_row || table_has_focus ? [] : [:dim]
      bar_fg = table_has_focus ? settings.theme_item(:window_border) : settings.theme_item(:foreground)

      RatatuiRuby::Text::Line.new(spans: [
                                    RatatuiRuby::Text::Span.new(content: ' ', style: row_style),
                                    RatatuiRuby::Text::Span.new(content: '│',
                                                                style: {
                                                                  fg: bar_fg, bg: row_style[:bg], modifiers: bar_modifiers
                                                                }),
                                    RatatuiRuby::Text::Span.new(content: ' ', style: row_style)
                                  ])
    else
      RatatuiRuby::Text::Line.new(spans: [RatatuiRuby::Text::Span.new(content: '   ', style: row_style)])
    end
  end

  total_col_width = widths[:checkbox].to_i
  raw_content_str = "#{indicator}#{checkbox}"

  padding_total = [total_col_width - raw_content_str.length, 0].max
  left_padding  = padding_total / 2
  right_padding = padding_total - left_padding

  indicator_fg = if selected_row
                   settings.theme_item(:selected_row_foreground)
                 else
                   (marked_row ? settings.theme_item(:selected_row_background) : row_style[:fg])
                 end
  indicator_bg = if selected_row
                   row_style[:bg]
                 else
                   (marked_row ? settings.theme_item(:background) : row_style[:bg])
                 end

  indicator_style = { fg: indicator_fg, bg: indicator_bg }
  indicator_style[:modifiers] = [:dim] unless selected_row

  checkbox_line = RatatuiRuby::Text::Line.new(spans: [
                                                RatatuiRuby::Text::Span.new(content: ' ' * left_padding,
                                                                            style: row_style),
                                                RatatuiRuby::Text::Span.new(content: indicator, style: indicator_style),
                                                RatatuiRuby::Text::Span.new(content: checkbox, style: row_style),
                                                RatatuiRuby::Text::Span.new(content: ' ' * right_padding,
                                                                            style: row_style)
                                              ])

  if @verb_table_view_active
    table = @library&.selected_verb_table
    template = table && VerbLanguageTemplates.fetch(table.language)
    definitions = if table&.custom
                    table.form_columns.each_with_index.map { |label, index| { key: "custom_#{index}", label: label } }
                  else
                    template ? template[:fields] : []
                  end
    divider_cell = lambda do
      if @show_table_dividers == true
        RatatuiRuby::Widgets::Cell.new(
          content: RatatuiRuby::Text::Line.new(spans: [
            RatatuiRuby::Text::Span.new(content: ' ', style: row_style),
            RatatuiRuby::Text::Span.new(content: '│', style: { fg: table_has_focus ? settings.theme_item(:window_border) : settings.theme_item(:foreground), bg: row_style[:bg], modifiers: table_has_focus ? [] : [:dim] }),
            RatatuiRuby::Text::Span.new(content: ' ', style: row_style)
          ]),
          style: row_style
        )
      else
        RatatuiRuby::Widgets::Cell.new(content: '   ')
      end
    end
    rtl_table = table&.language.to_s == 'he'
    cells = [RatatuiRuby::Widgets::Cell.new(content: checkbox_line, style: row_style), divider_cell.call]
    cells << highlighted_table_cell(card.term, widths[:term], row_style, highlight_style, search_regex, selected_row, term_hw, rtl_table)
    definitions.each_with_index do |definition, index|
      cells << divider_cell.call
      conditions = definition[:applies_when]
      applicable = conditions.nil? || conditions.all? { |key, expected| card.forms[key].to_s == expected.to_s }
      value = applicable ? card.forms[definition[:key]].to_s.strip : ''
      cells << highlighted_table_cell(value, widths[:forms][index].to_i, row_style, highlight_style, search_regex, selected_row, context_hw, rtl_table)
    end
    cells << divider_cell.call
    meaning_text = card.respond_to?(:meaning_for) ? card.meaning_for(table&.meaning_language || settings.language) : card.meaning
    # Include the extra padding allocated to the final column so the
    # ellipsis remains exactly one terminal position inside its right edge.
    meaning_width = [widths[:meaning].to_i + widths[:last_padding].to_i - 1, 1].max
    # Meaning direction follows the actual translated text, not the source verb-table language.
    # highlighted_table_cell detects RTL/LTR from the first strong character itself.
    cells << highlighted_table_cell(meaning_text, meaning_width, row_style, highlight_style, search_regex, selected_row, meaning_hw)
    return cells
  end

  safe_meaning_width = [widths[:meaning] - 2, 12].max

  cells = []
  cells << RatatuiRuby::Widgets::Cell.new(content: checkbox_line, style: row_style)
  cells << RatatuiRuby::Widgets::Cell.new(content: make_divider_line.call, style: row_style)

  # DOORGEGEVEN: Nu sturen we de pure handgeschreven boolean mee naar de cel!
  cells << highlighted_table_cell(card.term, widths[:term], row_style, highlight_style, search_regex, selected_row,
                                  term_hw)
  cells << RatatuiRuby::Widgets::Cell.new(content: make_divider_line.call, style: row_style)

  context_text = if @verb_table_view_active
                    verb_table = @library&.selected_verb_table
                    template = verb_table && VerbLanguageTemplates.fetch(verb_table.language)
                    if template
                      template[:fields].filter_map do |definition|
                        conditions = definition[:applies_when]
                        applicable = conditions.nil? || conditions.all? do |field_key, expected_value|
                          card.forms[field_key].to_s == expected_value.to_s
                        end
                        next unless applicable

                        value = card.forms[definition[:key]].to_s.strip
                        next if value.empty?

                        "#{definition[:label]}: #{value}"
                      end.join(' · ')
                    else
                      card.context
                    end
                  else
                    card.context
                  end

  cells << highlighted_table_cell(context_text, widths[:context], row_style, highlight_style, search_regex,
                                  selected_row, context_hw)
  cells << RatatuiRuby::Widgets::Cell.new(content: make_divider_line.call, style: row_style)

  meaning_text = if @verb_table_view_active && card.respond_to?(:meaning_for)
                   card.meaning_for(settings.language)
                 else
                   card.meaning
                 end
  cells << highlighted_table_cell(meaning_text, safe_meaning_width, row_style, highlight_style, search_regex,
                                  selected_row, meaning_hw)

  cells
end

def table_cell_rtl?(text)
  first_letter = text.to_s.each_char.find do |char|
    char.match?(/\p{L}/)
  end

  return false unless first_letter

  cp = first_letter.ord

  (0x0590..0x08FF).cover?(cp) ||
    (0xFB1D..0xFDFF).cover?(cp) ||
    (0xFE70..0xFEFF).cover?(cp)
end

def highlighted_table_cell(raw_text, max_width, base_style, highlight_style, search_regex, is_row_selected = false,
                           is_handwritten = false, force_right_align = false, center_align = false)
  raw_value = raw_text.to_s
  visual_field = RatinField.new
  visual_field.text = raw_value
  is_rtl = visual_field.direction == :rtl
  max_width = [max_width.to_i, 1].max

  layout_cache = (@table_visual_layout_cache ||= {})
  layout = layout_cache[raw_value]

  unless layout
    visual_field = RatinField.new
    visual_field.text = raw_value
    layout = visual_field.visual_layout

    layout_cache.clear if layout_cache.length >= 4096
    layout_cache[raw_value] = layout
  end

  visual_text = layout.map { |item| item[:char] }.join

  visible_layout = layout.dup
  prefix_text = +''
  suffix_text = +''

  if Unicode::DisplayWidth.of(visual_text) > max_width
    target_space = [max_width - 1, 0].max
    retained_layout = []
    current_width = 0

    # Zoek eerst de eerste match in de oorspronkelijke logische tekst.
    match_positions = []
    if search_regex
      first_match = raw_value.match(search_regex)

      if first_match
        match_start = raw_value[0...first_match.begin(0)].to_s.codepoints.length
        match_end = match_start + first_match[0].codepoints.length

        match_positions = layout.each_index.select do |i|
          indices = layout[i][:logical_indices] || []
          indices.any? { |index| index >= match_start && index < match_end }
        end
      end
    end

    if !match_positions.empty? && max_width >= 3
      # Maak een venster rond de gevonden match in de visuele layout.
      first_pos = match_positions.min
      last_pos = match_positions.max

      window_width = lambda do |first, last|
        layout[first..last].sum do |item|
          Unicode::DisplayWidth.of(item[:char])
        end
      end

      left = first_pos
      right = last_pos
      current_width = window_width.call(left, right)

      # Reserveer ruimte voor de ellipsen aan beide kanten.
      budget = [max_width - 2, 1].max

      if current_width <= budget
        expand_left = true

        while true
          candidate_left = left - 1
          candidate_right = right + 1

          left_width = if candidate_left >= 0
                         Unicode::DisplayWidth.of(layout[candidate_left][:char])
                       else
                         Float::INFINITY
                       end
          right_width = if candidate_right < layout.length
                          Unicode::DisplayWidth.of(layout[candidate_right][:char])
                        else
                          Float::INFINITY
                        end

          break if left_width == Float::INFINITY && right_width == Float::INFINITY

          added = false

          # Alternate left and right to show context around the match.
          if expand_left
            if left_width.finite? && current_width + left_width <= budget
              left = candidate_left
              current_width += left_width
              added = true
            elsif right_width.finite? && current_width + right_width <= budget
              right = candidate_right
              current_width += right_width
              added = true
            end
          elsif right_width.finite? && current_width + right_width <= budget
            right = candidate_right
            current_width += right_width
            added = true
          elsif left_width.finite? && current_width + left_width <= budget
            left = candidate_left
            current_width += left_width
            added = true
          end

          break unless added

          expand_left = !expand_left
        end

        retained_layout = layout[left..right]
        prefix_text = left.positive? ? '…' : ''
        suffix_text = right < layout.length - 1 ? '…' : ''
      end
    end

    # Geen bruikbare match, of de match past niet in het venster:
    # behoud het bestaande gedrag voor inkorten.
    if retained_layout.empty?
      current_width = 0

      if is_rtl
        layout.reverse_each do |item|
          width = Unicode::DisplayWidth.of(item[:char])
          break if current_width + width > target_space

          retained_layout.unshift(item)
          current_width += width
        end

        padding_needed = target_space - current_width
        prefix_text = ' ' * padding_needed + '…'
        suffix_text = ''
      else
        layout.each do |item|
          width = Unicode::DisplayWidth.of(item[:char])
          break if current_width + width > target_space

          retained_layout << item
          current_width += width
        end

        padding_needed = target_space - current_width
        suffix_text = ' ' * padding_needed + '…'
        prefix_text = ''
      end
    end
    visible_layout = retained_layout
    visual_text = prefix_text +
                  visible_layout.map { |item| item[:char] }.join +
                  suffix_text
  end

  spans = highlighted_table_cell_spans(
    raw_value, visual_text, base_style, highlight_style, search_regex,
    is_row_selected, is_handwritten,
    visible_layout, prefix_text, suffix_text
  )

  if spans.empty?
    final_base = base_style.dup
    final_base[:modifiers] = Array(final_base[:modifiers]) | [:italic] if is_handwritten
    spans << RatatuiRuby::Text::Span.new(content: ' ', style: final_base)
  end

  # Center selected drill columns without changing the visual order of RTL text.
  # Other callers retain the existing direction-aware alignment.
  if center_align
    visible_width = Unicode::DisplayWidth.of(visual_text)
    padding = [max_width - visible_width, 0].max
    left_padding = padding / 2
    spans.unshift(RatatuiRuby::Text::Span.new(content: ' ' * left_padding, style: base_style)) if left_padding.positive?
    right_padding = padding - left_padding
    spans << RatatuiRuby::Text::Span.new(content: ' ' * right_padding, style: base_style) if right_padding.positive?
  elsif force_right_align || table_cell_rtl?(raw_value)
    # Right-align RTL cells by adding leading spaces.
    # Keep the text in its existing visual order.
    visible_width = Unicode::DisplayWidth.of(visual_text)
    leading_padding = [max_width - visible_width, 0].max

    if leading_padding.positive?
      spans.unshift(
        RatatuiRuby::Text::Span.new(
          content: ' ' * leading_padding,
          style: base_style
        )
      )
    end
  end

  protected_spans = [
    RatatuiRuby::Text::Span.new(
      content: "\u2066",
      style: base_style
    )
  ] + spans + [
    RatatuiRuby::Text::Span.new(
      content: "\u2069",
      style: base_style
    )
  ]

  line = RatatuiRuby::Text::Line.new(
    spans: protected_spans
  )

  RatatuiRuby::Widgets::Cell.new(content: line, style: base_style)
rescue Regexp::TimeoutError
  notify_regex_timeout
  highlighted_table_cell(raw_text, max_width, base_style, highlight_style, nil, is_row_selected, is_handwritten, force_right_align, center_align)
end

# DE ABSOLUTE DOORBRAAK: Voegt :italic rechtstreeks samen op het diepste Span-niveau!
def highlighted_spans(text, base_style, highlight_style, regex, is_row_selected = false, is_handwritten = false)
  settings = AppConfig.settings

  # Definieer de waterdichte Latijn/ASCII filter-grendel
  is_ascii_or_cyrillic = lambda do |char|
    char && char.match?(/\A(?:[\x00-\x7F]|\p{Cyrillic})\z/)
  end

  # Hulpmethode om modifiers veilig en taalspecifiek te versmelten
  build_span_style = lambda do |raw_style, content_str|
    style_copy = raw_style.dup
    # We activeren :italic ALLEEN als de i-toets aan staat ÉN het segment non-Latijns is!
    if is_handwritten && is_ascii_or_cyrillic.call(content_str[0])
      style_copy[:modifiers] = Array(style_copy[:modifiers]) | [:italic]
    end
    style_copy
  end

  # Construeer de highlight-stijl voor actieve zoekacties op de cursorbalk
  effective_highlight = highlight_style.dup
  if is_row_selected && AppConfig.settings.respond_to?(:theme_item)
    begin
      effective_highlight = {
        fg: settings.theme_item(:background),
        bg: settings.theme_item(:search_results_background),
        modifiers: [:underlined]
      }
    rescue StandardError
      effective_highlight = highlight_style.dup
    end
  end

  # KORTE ROUTE: Als er geen actieve zoekterm/regex match is, splitsen we puur op script-type
  unless regex && text =~ regex
    spans = []
    segment = +''

    # GRAPHEME CLUSTER PARSER: splitst zuiver op visuele letters incl. klinkers via grapheme_clusters
    text.grapheme_clusters.each do |grapheme|
      # Kijk naar het eerste basiskarakter van het cluster voor de ASCII-check
      first_char = grapheme.chars.first

      if segment.empty?
        segment << grapheme
      elsif is_ascii_or_cyrillic.call(segment.chars.first) == is_ascii_or_cyrillic.call(first_char)
        segment << grapheme
      else
        spans << RatatuiRuby::Text::Span.new(content: segment, style: build_span_style.call(base_style, segment))
        segment = +'' << grapheme
      end
    end
    unless segment.empty?
      spans << RatatuiRuby::Text::Span.new(content: segment, style: build_span_style.call(base_style, segment))
    end
    return spans
  end

  # LANGE ROUTE: Er is een actieve zoek-highlight! We splitsen de regex-matches op én filteren op taal
  spans = []
  current_pos = 0

  text.to_enum(:scan, regex).each do
    match_text = Regexp.last_match[0]
    match_index = Regexp.last_match.begin(0)

    # 1. Verwerk het voorlopende tekstsegment (vòòr de match)
    if match_index > current_pos
      pre_text = text[current_pos...match_index]
      pre_text.chars.each do |c|
        spans << RatatuiRuby::Text::Span.new(content: c, style: build_span_style.call(base_style, c))
      end
    end

    # 2. Verwerk de zoek-highlight match zelf op karakterniveau
    match_text.chars.each do |c|
      spans << RatatuiRuby::Text::Span.new(content: c, style: build_span_style.call(effective_highlight, c))
    end

    current_pos = match_index + match_text.length
  end

  # 3. Verwerk het resterende tekstsegment (na de laatste match)
  if current_pos < text.length
    post_text = text[current_pos..]
    post_text.chars.each do |c|
      spans << RatatuiRuby::Text::Span.new(content: c, style: build_span_style.call(base_style, c))
    end
  end

  spans
rescue Regexp::TimeoutError
  notify_regex_timeout
  highlighted_spans(text, base_style, highlight_style, nil, is_row_selected, is_handwritten)
end

def highlighted_table_cell_spans(raw_text, visual_text, base_style, highlight_style, regex,
                                 is_row_selected = false, is_handwritten = false,
                                 visible_layout = nil, prefix_text = '', suffix_text = '')
  unless regex
    return highlighted_spans(
      visual_text, base_style, highlight_style, regex,
      is_row_selected, is_handwritten
    )
  end

  raw = raw_text.to_s
  field = RatinField.new
  field.text = raw
  layout = visible_layout || field.visual_layout

  matched_indices = {}

  if @last_regex == true
    # Regexmodus: zoek in de oorspronkelijke tekst.
    raw.to_enum(:scan, regex).each do
      match = Regexp.last_match
      start_cp = raw[0...match.begin(0)].to_s.codepoints.length
      end_cp = start_cp + match[0].codepoints.length
      (start_cp...end_cp).each { |index| matched_indices[index] = true }
    end
  else
    # Normale zoekmodus: normaliseer naar NFD en onthoud
    # bij welk oorspronkelijk teken ieder teken hoort.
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

  effective_highlight = highlight_style.dup
  settings = AppConfig.settings

  if is_row_selected && settings.respond_to?(:theme_item)
    begin
      effective_highlight = {
        fg: settings.theme_item(:background),
        bg: settings.theme_item(:search_results_background),
        modifiers: [:underlined]
      }
    rescue StandardError
      effective_highlight = highlight_style.dup
    end
  end

  is_ascii_or_cyrillic = lambda do |char|
    char && char.match?(/\A(?:[\x00-\x7F]|\p{Cyrillic})\z/)
  end

  build_style = lambda do |style, text|
    result = style.dup
    first_char = text.each_char.find { |c| !c.match?(/\p{M}/) } || text[0]

    if is_handwritten && first_char && is_ascii_or_cyrillic.call(first_char)
      result[:modifiers] = Array(result[:modifiers]) | [:italic]
    end

    result
  end

  spans = []
  current_type = nil
  current_script = nil
  buffer = +''

  flush = lambda do
    unless buffer.empty?
      style = current_type == :highlight ? effective_highlight : base_style
      spans << RatatuiRuby::Text::Span.new(
        content: buffer.dup,
        style: build_style.call(style, buffer)
      )
      buffer.clear
    end
  end

  # Kunstmatige opvulling en ellipsis zijn nooit zoekresultaten.
  unless prefix_text.empty?
    current_type = :base
    buffer << prefix_text
  end

  layout.each do |item|
    cluster = item[:char]
    next unless cluster

    indices = item[:logical_indices] ||
              (item[:logical_index]...item[:logical_end]).to_a

    type = indices.any? { |index| matched_indices[index] } ? :highlight : :base
    first_char = cluster.each_char.find { |char| !char.match?(/\p{M}/) } || cluster.each_char.first
    script_type = first_char && is_ascii_or_cyrillic.call(first_char)

    flush.call if !buffer.empty? &&
                  (current_type != type || current_script != script_type)

    current_type = type
    current_script = script_type
    buffer << cluster
  end

  unless suffix_text.empty?
    flush.call if !buffer.empty? && current_type != :base

    current_type = :base
    buffer << suffix_text
  end

  flush.call

  # Veiligheidscontrole: geef bij onverwachte verschillen de bestaande
  # renderer voorrang, zodat er geen tekst uit de cel verdwijnt.
  if spans.map(&:content).join != visual_text.to_s
    return highlighted_spans(
      visual_text, base_style, highlight_style, regex,
      is_row_selected, is_handwritten
    )
  end

  spans
rescue Regexp::TimeoutError
  notify_regex_timeout
  highlighted_spans(visual_text, base_style, highlight_style, nil, is_row_selected, is_handwritten)
end

def alternate_table_row_background(background, foreground)
  return nil unless background.is_a?(String) && background.match?(/\A#(?:[0-9a-fA-F]{6})\z/)
  return nil unless foreground.is_a?(String) && foreground.match?(/\A#(?:[0-9a-fA-F]{6})\z/)

  rgb = background[1..].scan(/../).map { |value| value.to_i(16) }
  target = foreground[1..].scan(/../).map { |value| value.to_i(16) }

  adjusted = rgb.zip(target).map do |value, tone|
    (value + (tone - value) * 0.15).round
  end

  format('#%02X%02X%02X', *adjusted)
end

def table_row_style(selected, visually_active, colors, alternate_background = nil, hovered = false)
  unless selected
    if hovered
      return {
        fg: colors[:foreground],
        bg: tree_hover_background(
          colors[:background],
          colors[:foreground]
        )
      }
    end

    return { bg: alternate_background } if alternate_background
    return {}
  end

  # =========================================================================
  # TABELRIJ IS GEGARANDEERD GESELECTEERD:
  # =========================================================================
  is_table_focused = visually_active || (@active_focus == :table || (@active_focus == :replace_mode && @last_focus == :table))

  active_popup_type = begin
    @popup.active_popup[:type].to_sym
  rescue StandardError
    nil
  end

  is_overlay_active = %i[popup menu command_mode].include?(@active_focus) ||
                      (defined?(@popup) && @popup && @popup.respond_to?(:active?) && @popup.active?) ||
                      %i[help about form].include?(active_popup_type)

  # COUPLING TRACE-BRANDMUUR:
  # Inspecteer alle mogelijke historische registers om te bepalen of de Table
  # the absolute starting point of the current action chain.
  came_from_table =
    (defined?(@focus_before_help) && @focus_before_help == :table) ||
    (defined?(@cockpit_panel_anchor) && @cockpit_panel_anchor == :table) ||
    (defined?(@menu_origin_focus) && @menu_origin_focus == :table) ||
    (defined?(@last_focus) && @last_focus == :table)

  table_context_menu_open =
    defined?(@popup) && @popup&.active? &&
    @popup.active_popup[:type] == :context_menu &&
    @popup.active_popup[:context_menu_source] == :table

  if table_context_menu_open
    # Keep the selected row at normal brightness while the context menu is open.
    { fg: colors[:selected_fg], bg: colors[:selected_bg], modifiers: [] }
  elsif is_table_focused
    # 1. Actieve stand: Table heeft focus ➔ Felle cursorbalk!
    { fg: colors[:selected_fg], bg: colors[:selected_bg] }
  elsif is_overlay_active && came_from_table
    # 2. Popup/Menu/Command-mode actief EN table was de diepe herkomst ➔ Gedimd vasthouden!
    { fg: colors[:selected_fg], bg: colors[:selected_bg], modifiers: [:dim] }
  else
    # 3. Ruststand: Focus ligt bij de Tree ➔ Verberg de balk,
    # maar behoud de alternate row background.
    style = { fg: colors[:foreground], modifiers: [:dim] }
    style[:bg] = alternate_background if alternate_background
    style
  end
end

def render_table_widget(tui, frame, region, widths, rows)
  constraints = [tui.constraint(:length, widths[:checkbox])]
  if @verb_table_view_active
    widths[:content_columns].each_with_index do |width, index|
      constraints << tui.constraint(:length, widths[:divider])
      constraints << tui.constraint(:length, width + (index == widths[:content_columns].length - 1 ? widths[:last_padding].to_i : 0))
    end
  else
    constraints.concat([
      tui.constraint(:length, widths[:divider]), tui.constraint(:length, widths[:term]),
      tui.constraint(:length, widths[:divider]), tui.constraint(:length, widths[:context]),
      tui.constraint(:length, widths[:divider]), tui.constraint(:length, widths[:meaning] + 3)
    ])
  end
  frame.render_widget(tui.table(rows: rows, widths: constraints, column_spacing: 0,
                                highlight_symbol: ' ', highlight_spacing: :always), region)
end
def render_table_scrollbar(tui, frame, region, total_rows, colors, visually_active)
  return unless total_rows > region.height.to_i

  settings = AppConfig.settings

  visible_height = [(@table_visible_height || region.height).to_i, 1].max
  max_offset = [total_rows - visible_height, 0].max
  current_offset = current_table_viewport_offset(
    @search_matches && @search_matches.any?
  )

  position =
    if max_offset.positive?
      (current_offset.to_f / max_offset * (total_rows - 1)).round
    else
      0
    end

  thumb_style =
    if visually_active
      {
        fg: colors[:active_border]
      }
    else
      {
        fg: settings.theme_item(
          :foreground
        ),
        modifiers: [:dim]
      }
    end

  scrollbar_widget = tui.scrollbar(
    content_length: total_rows,
    position: position,
    orientation: :vertical_right,
    thumb_symbol: '┆',
    track_symbol: '│',
    begin_symbol: '│',
    end_symbol: settings.corner == :rounded ? '╯' : '┘',
    thumb_style: tui.style(
      fg: thumb_style
    ),
    track_style: tui.style(
      fg: thumb_style
    )
  )

  frame.render_widget(scrollbar_widget, region)
end