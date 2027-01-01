require_relative '../lib/ratin_field'

class PopupView
  def self.draw(frame, popup_data, tui = nil, keyboard_layout = nil)
    return if popup_data.nil?

    if popup_data[:type] == :context_menu
      draw_context_menu(frame, popup_data)
    elsif popup_data[:type] == :form
      draw_form_popup(frame, popup_data, keyboard_layout)
      draw_context_menu(frame, popup_data[:form_context_menu]) if popup_data[:form_context_menu]
    else
      draw_text_popup(frame, popup_data, tui, keyboard_layout)
    end
  end

  def self.wrap_popup_row(row, width, allow_ellipsis: true)
    row = row.to_s.gsub(/[\u2066\u2069]/, '')
    width = [width.to_i, 1].max

    return [''] if row.empty?

    clean_row = row.strip.gsub(/[\u200E\u200F\u2068\u2069]/, '')
    first_alpha = clean_row.chars.find { |c| c =~ /[[:alpha:]]/ }
    is_rtl_row = false
    if first_alpha
      cp = first_alpha.ord
      is_rtl_row = (0x0590..0x05FF).include?(cp) || (0x0600..0x06FF).include?(cp)
    end

    clusters = row.grapheme_clusters

    if Unicode::DisplayWidth.of(row) <= width
      tmp_field = RatinField.new
      tmp_field.text = row
      visual_text = tmp_field.visual_layout.map { |item| item[:char] }.join
      return ["\u2066#{visual_text}\u2069"]
    end

    # Wrapped bullet-list items align continuation lines with the
    # first character after the "- " marker.
    if row.lstrip.start_with?('-')
      bullet_marker = row.index('-')
      indent = bullet_marker + 2
    else
      # Only a colon surrounded by spaces acts as an indentation marker.
      # Use the first such marker; other colons remain part of the text.
      indentation_marker = row.index(' : ')
      indent = indentation_marker ? indentation_marker + 3 : 0
    end

    result = []
    remaining_clusters = clusters
    first_line = true

    while remaining_clusters.length > 0
      prefix_spaces = first_line ? '' : (' ' * indent)
      available_width = [width - prefix_spaces.length, 1].max

      current_width = 0
      take_count = 0
      remaining_clusters.each do |cluster|
        w = Unicode::DisplayWidth.of(cluster)
        break if current_width + w > available_width

        current_width += w
        take_count += 1
      end

      if take_count.zero?
        if width == 1
          result << (allow_ellipsis ? '…' : '')
          break
        end
        take_count = 1
      end

      if take_count >= remaining_clusters.length
        logische_regel = remaining_clusters.join
        tmp_field = RatinField.new
        tmp_field.text = logische_regel
        visual_text = tmp_field.visual_layout.map { |item| item[:char] }.join
        result << "#{prefix_spaces}\u2066#{visual_text}\u2069"
        break
      end

      target_space = [available_width - (allow_ellipsis ? 1 : 0), 0].max
      candidate_clusters = remaining_clusters[0, take_count]
      break_position = candidate_clusters.rindex { |c| c =~ /\s/ }

      cut_position = if break_position && break_position.positive?
                       break_position + 1
                     else
                       take_count
                     end

      current_line_clusters = remaining_clusters[0, cut_position]

      line_width = 0
      final_clusters = []
      current_line_clusters.each do |cluster|
        w = Unicode::DisplayWidth.of(cluster)
        break if line_width + w > target_space

        final_clusters << cluster
        line_width += w
      end

      padding_needed = target_space - line_width

      # GEÜPDATE: Plaats de '…' alleen als allow_ellipsis true is!
      ellipsis_char = allow_ellipsis ? '…' : ''

      logische_regel = if is_rtl_row
                         ' ' * padding_needed + ellipsis_char + final_clusters.join
                       else
                         final_clusters.join + ' ' * padding_needed + ellipsis_char
                       end

      tmp_field = RatinField.new
      tmp_field.text = logische_regel
      visual_text = tmp_field.visual_layout.map { |item| item[:char] }.join
      result << "#{prefix_spaces}\u2066#{visual_text}\u2069"

      remaining_clusters = remaining_clusters[cut_position..] || []
      first_line = false
    end

    result
  end

  # Bepaal de uitlijning aan de hand van de eerste sterke letter.
  # Een leeg veld gebruikt de richting van de placeholder; zodra de gebruiker
  # tekst invoert, bepaalt de richting van die tekst de uitlijning.
  def self.input_field_alignment(field_obj)
    text = field_obj.respond_to?(:text) ? field_obj.text.to_s : ''

    direction = if text.empty?
                  placeholder = field_obj.respond_to?(:placeholder) ? field_obj.placeholder.to_s : ''
                  if !placeholder.empty? && field_obj.respond_to?(:detect_direction)
                    field_obj.detect_direction(placeholder)
                  elsif field_obj.respond_to?(:direction)
                    field_obj.direction
                  else
                    :ltr
                  end
                elsif field_obj.respond_to?(:direction)
                  field_obj.direction
                else
                  :ltr
                end

    %i[rtl right_to_left].include?(direction.to_s.downcase.to_sym) ? :right : :left
  end

  def self.draw_text_popup(frame, popup_data, tui, keyboard_layout = nil)
    footer_key =
      popup_data[:footer_key] ||
      case popup_data[:type]
      when :confirm
        :alert_cancel_ok
      else
        :alert_ok
      end

    footer = AppConfig.settings.language_string(footer_key)

    cleaned_message = popup_data[:message].to_s
    alignment = popup_data[:alignment] || :center

    # ============================================================
    # HELP POPUP
    # ============================================================
    if %i[help study_session_help].include?(popup_data[:type])
      message_rows = cleaned_message.split("\n")
      message_rows = [''] if message_rows.empty?
      footer_rows = [footer]

      layout_cache_key = [
        popup_data[:type],
        popup_data[:title].to_s,
        cleaned_message,
        footer,
        frame.area.width,
        frame.area.height
      ]

      layout_cache = popup_data[:help_scroll_layout_cache]

      layout =
        if layout_cache && layout_cache[:key] == layout_cache_key
          layout_cache[:layout]
        else
          calculated_layout = calculate_help_scroll_layout(
            frame,
            popup_data,
            message_rows,
            footer_rows
          )

          popup_data[:help_scroll_layout_cache] = {
            key: layout_cache_key,
            layout: calculated_layout
          }

          calculated_layout
        end

      dimensions = layout[:dimensions]
      message_visual_rows = layout[:message_visual_rows]
      scrollable_height = layout[:scrollable_height]
      max_scroll = layout[:max_scroll]
      popup_data[:max_scroll] = max_scroll
      popup_data[:scrollable_height] = scrollable_height
      show_scrollbar = layout[:show_scrollbar]
      show_more = layout[:show_more]

      scroll_y = [
        [popup_data[:scroll_y].to_i, 0].max,
        max_scroll
      ].min

      popup_data[:scroll_y] = scroll_y

      box_height = dimensions[:full_height].to_i

      popup_area = calculate_centered_rect(
        frame.area,
        dimensions[:full_width],
        box_height
      )

      set_popup_mouse_close_region(popup_data, popup_area)
      set_popup_mouse_back_region(popup_data, popup_area)

      contents_block = build_text_popup_block(popup_data, keyboard_layout)

      frame.render_widget(
        RatatuiRuby::Widgets::Clear.new,
        popup_area
      )

      frame.render_widget(
        contents_block,
        popup_area
      )

      inner_area = contents_block.inner(popup_area)
      scrollbar_width = show_scrollbar ? 1 : 0

      text_area = RatatuiRuby::Layout::Rect.new(
        inner_area.x,
        inner_area.y,
        inner_area.width,
        inner_area.height
      )

      footer_visual_rows = footer_rows.map do |line|
        {
          text: line,
          footer: true
        }
      end

      render_text_popup_content(
        frame,
        text_area,
        message_visual_rows,
        alignment,
        scroll_y,
        popup_data,
        footer_visual_rows,
        scrollable_height,
        max_scroll,
        show_more
      )

      render_text_popup_scrollbar(
        frame,
        popup_area,
        scrollable_height,
        message_visual_rows.length,
        show_scrollbar,
        scroll_y,
        max_scroll
      )

      return
    end

    # ============================================================
    # NIET-HELP POPUPS
    # ============================================================
    message_rows = cleaned_message.sub(/\n+\z/, '').split("\n", -1)
    # Keep a visible blank line between the warning text and the Enter hint.
    rows = message_rows + [''] + [footer]

    dimensions = calculate_text_popup_dimensions(
      frame,
      popup_data,
      rows,
      reserve_scrollbar: false
    )

    visual_rows = build_text_popup_visual_rows(
      rows,
      dimensions[:text_width]
    )

    visible_height_inside = dimensions[:visible_height_inside]

    popup_area = calculate_centered_rect(
      frame.area,
      dimensions[:full_width],
      dimensions[:full_height]
    )

    set_popup_mouse_close_region(popup_data, popup_area)

    contents_block = build_text_popup_block(popup_data, keyboard_layout)

    frame.render_widget(
      RatatuiRuby::Widgets::Clear.new,
      popup_area
    )

    frame.render_widget(
      contents_block,
      popup_area
    )

    inner_area = contents_block.inner(popup_area)

    text_area = RatatuiRuby::Layout::Rect.new(
      inner_area.x,
      inner_area.y,
      inner_area.width,
      inner_area.height
    )

    message_visual_rows = visual_rows.reject { |row| row[:footer] }
    footer_visual_rows  = visual_rows.select { |row| row[:footer] }

    render_text_popup_content(
      frame,
      text_area,
      message_visual_rows,
      alignment,
      0,
      popup_data,
      footer_visual_rows,
      visible_height_inside,
      0,
      false
    )
  end

  def self.calculate_text_popup_dimensions(
    frame,
    popup_data,
    rows,
    reserve_scrollbar: false
  )
    longest_line_length = rows.map do |row|
      Unicode::DisplayWidth.of(row.to_s.gsub(/[\u200E\u200F\u2066-\u2069]/, ''))
    end.max || 1

    title_width = Unicode::DisplayWidth.of(
      popup_data[:title].to_s
    )

    is_help_page =
      popup_data[:type] == :help &&
      popup_data[:message].to_s !=
      AppConfig.settings.language_string(:help_main).to_s

    header_width = Unicode::DisplayWidth.of(
      is_help_page ? ' ← | × ' : ' × '
    )

    requested_max_width = popup_data[:max_width].to_i
    max_popup_width = requested_max_width.positive? ? [[requested_max_width, 20].max, 66].min : 66
    scrollbar_width = reserve_scrollbar ? 1 : 0

    if popup_data[:type] == :help
      # Re-wrap at each candidate width until the measured display rows and
      # the popup width agree. Continuation indentation is part of each row's
      # visible width and must be included in every pass.
      max_available_width = [
        max_popup_width,
        frame.area.width - 2
      ].min
      candidate_full_width = max_available_width
      full_width = candidate_full_width
      visited_widths = {}

      loop do
        # A repeated width means indentation caused a cycle. Use the widest
        # width in that cycle so the final wrapped rows are not clipped.
        if visited_widths.key?(candidate_full_width)
          full_width = visited_widths.keys.max
          break
        end
        visited_widths[candidate_full_width] = true

        candidate_text_width = [
          candidate_full_width - 4,
          1
        ].max
        widest_display_row = 1

        rows.each do |row|
          wrapped_rows = wrap_popup_row(
            row,
            candidate_text_width,
            allow_ellipsis: false
          )

          wrapped_rows.each do |display_row|
            display_width = Unicode::DisplayWidth.of(
              display_row.to_s.gsub(/[\u200E\u200F\u2066-\u2069]/, '').rstrip
            )
            widest_display_row = [widest_display_row, display_width].max
          end
        end

        required_width = [
          widest_display_row + 4,
          title_width + header_width + 3
        ].max
        next_full_width = [required_width, max_available_width].min

        if next_full_width == candidate_full_width
          full_width = candidate_full_width
          break
        end

        if visited_widths.key?(next_full_width)
          cycle_widths = visited_widths.keys.drop_while do |width|
            width != next_full_width
          end
          full_width = (cycle_widths + [candidate_full_width]).max
          break
        end

        candidate_full_width = next_full_width
      end

      required_width = full_width
    else
      required_width = [
        longest_line_length + 4,
        title_width + header_width + 3
      ].max
    end

    full_width = [
      required_width,
      max_popup_width,
      frame.area.width - 2
    ].min

    text_width = [
      full_width - 4,
      1
    ].max

    total_visual_lines = rows.sum do |row|
      wrap_popup_row(row, text_width).length
    end

    needed_box_height = total_visual_lines + 2

    # Keep every popup inside the terminal with a small outer margin.
    # Previously only help popups were height-limited, so a long or
    # unexpectedly wrapped info message could cover the entire interface.
    max_terminal_box_height = [
      [frame.area.height - 4, 5].max,
      frame.area.height
    ].min

    full_height = [
      [needed_box_height, 5].max,
      max_terminal_box_height
    ].min

    visible_height_inside = [
      full_height - 2,
      1
    ].max

    {
      full_width: full_width,
      full_height: full_height,
      text_width: text_width,
      visible_height_inside: visible_height_inside,
      scrollbar_width: scrollbar_width
    }
  end

  def self.build_text_popup_visual_rows(rows, text_width)
    visual_rows = []

    rows.each_with_index do |row, index|
      wrapped_rows = wrap_popup_row(row, text_width, allow_ellipsis: false)

      wrapped_rows.each do |wrapped_row|
        visual_rows << {
          text: wrapped_row,
          footer: index == rows.length - 1
        }
      end
    end

    visual_rows
  end

  def self.set_popup_mouse_hint_key_regions(popup_data, text, region, alignment: :center)
    popup_data[:mouse_hint_key_regions] ||= []
    visible_text = text.to_s.gsub(/[\u200E\u200F\u2066-\u2069]/, '')
    matches = visible_text.to_enum(:scan, /<(Enter|Esc)>|↵\s*(Enter)|(?<![[:alnum:]])(Enter|Esc)(?![[:alnum:]])/i)
    matches.each do
      match = Regexp.last_match
      token = match.captures.compact.first
      token_start = match.begin(0) + (match[0].start_with?('<') ? 1 : match[0].index(token))
      prefix_width = Unicode::DisplayWidth.of(visible_text[0...token_start])
      token_width = Unicode::DisplayWidth.of(token)
      line_width = Unicode::DisplayWidth.of(visible_text)
      line_x = alignment == :center ? region[:x] + [(region[:width] - line_width) / 2, 0].max : region[:x]
      # Combined Enter/Esc hints render both key labels one cell later than
      # the calculated text origin; extend each hitbox to cover the last letter.
      combined_key_hint = visible_text.match?(/<Enter>/i) && visible_text.match?(/<Esc>/i)
      key_offset = combined_key_hint ? 1 : 0
      popup_data[:mouse_hint_key_regions] << {
        key: token.match?(/esc/i) ? :escape : :enter,
        # The hitbox covers only the key name, not the surrounding brackets.
        x: line_x + prefix_width + key_offset,
        y: region[:y],
        width: token_width,
        height: 1
      }
    end
  end

  def self.set_popup_mouse_close_region(popup_data, popup_area)
    popup_data[:mouse_close_region] = {
      x: popup_area.x + popup_area.width - 3,
      y: popup_area.y,
      width: 1,
      height: 1
    }
  end

  def self.set_popup_mouse_back_region(popup_data, popup_area)
    is_help_page =
      popup_data[:type] == :help &&
      popup_data[:message].to_s !=
      AppConfig.settings.language_string(:help_main).to_s

    unless is_help_page
      popup_data.delete(:mouse_back_region)
      return
    end

    popup_data[:mouse_back_region] = {
      x: popup_area.x + popup_area.width - 7,
      y: popup_area.y,
      width: 1,
      height: 1
    }
  end

  def self.build_text_popup_block(popup_data, keyboard_layout = nil)
    titles = []

    is_help_page =
      popup_data[:type] == :help &&
      popup_data[:message].to_s !=
      AppConfig.settings.language_string(:help_main).to_s

    header_spans = if is_help_page
                     [
                       RatatuiRuby::Text::Span.new(
                         content: ' ← ',
                         style: {
                           fg: AppConfig.settings.theme_item(:window_border),
                           bg: AppConfig.settings.theme_item(:background)
                         }
                       ),
                       RatatuiRuby::Text::Span.new(
                         content: '|',
                         style: {
                           fg: AppConfig.settings.theme_item(:window_title),
                           bg: AppConfig.settings.theme_item(:background),
                           modifiers: popup_data[:title_bold] ? [:bold] : []
                         }
                       ),
                       RatatuiRuby::Text::Span.new(
                         content: ' × ',
                         style: {
                           fg: AppConfig.settings.theme_item(:window_border),
                           bg: AppConfig.settings.theme_item(:background)
                         }
                       )
                     ]
                   else
                     [
                       RatatuiRuby::Text::Span.new(
                         content: ' × ',
                         style: {
                           fg: AppConfig.settings.theme_item(:window_border),
                           bg: AppConfig.settings.theme_item(:background)
                         }
                       )
                     ]
                   end

    titles << {
      content: RatatuiRuby::Text::Line.new(spans: header_spans),
      alignment: :right,
      position: :top
    }

    RatatuiRuby::Widgets::Block.new(
      title: popup_data[:title],
      titles: titles,
      title_style: {
        fg: AppConfig.settings.theme_item(:window_title),
        bg: AppConfig.settings.theme_item(:background),
        modifiers: popup_data[:title_bold] ? [:bold] : []
      },
      border_style: {
        fg: AppConfig.settings.theme_item(:window_border),
        bg: AppConfig.settings.theme_item(:background)
      },
      style: {
        bg: AppConfig.settings.theme_item(:background)
      },
      borders: [:all],
      border_type: AppConfig.settings.corner
    )
  end

  def self.draw_context_menu(frame, popup_data)
    items = popup_data[:items] || []
    return if items.empty?

    x = popup_data[:x].to_i
    y = popup_data[:y].to_i
    selected = popup_data[:selected_index].to_i
    disabled_actions = popup_data[:disabled_actions] || []
    actions = popup_data[:actions] || []

    longest_item_width = items.reject { |item| item == :separator }
                          .map { |item| Unicode::DisplayWidth.of(item.to_s) }
                          .max || 0
    title_width = Unicode::DisplayWidth.of(popup_data[:title].to_s)
    width = [longest_item_width + 4, title_width + 4].max
    height = items.length + 2

    width = [width, frame.area.width].min
    height = [height, frame.area.height].min

    x = [[x, 0].max, frame.area.width - width].min
    y = [[y, 0].max, frame.area.height - height].min

    popup_data[:x] = x
    popup_data[:y] = y

    area = RatatuiRuby::Layout::Rect.new(x, y, width, height)

    block = RatatuiRuby::Widgets::Block.new(
      title: popup_data[:title] || 'Acties',
      border_style: {
        fg: AppConfig.settings.theme_item(:window_border),
        bg: AppConfig.settings.theme_item(:background)
      },
      style: {
        bg: AppConfig.settings.theme_item(:background)
      },
      borders: [:all],
      border_type: AppConfig.settings.corner
    )

    frame.render_widget(RatatuiRuby::Widgets::Clear.new, area)
    frame.render_widget(block, area)

    inner = block.inner(area)

    lines = items.each_with_index.map do |item, index|
      if item == :separator
        span = RatatuiRuby::Text::Span.new(
          content: '─' * inner.width,
          style: {
            fg: AppConfig.settings.theme_item(:foreground),
            modifiers: [:dim],
            bg: AppConfig.settings.theme_item(:background)
          }
        )

        RatatuiRuby::Text::Line.new(spans: [span])
      else
        disabled = disabled_actions.include?(actions[index])

        is_selected = index == selected

        style = if is_selected
                  {
                    fg: AppConfig.settings.theme_item(:foreground),
                    bg: AppConfig.settings.theme_item(:selection_background),
                    modifiers: popup_data[:submenu_hovered] == true ? [:dim] : []
                  }
                elsif disabled
                  {
                    fg: AppConfig.settings.theme_item(:foreground),
                    bg: AppConfig.settings.theme_item(:background),
                    modifiers: [:dim]
                  }
                else
                  {
                    fg: AppConfig.settings.theme_item(:foreground),
                    bg: AppConfig.settings.theme_item(:background)
                  }
                end

        has_submenu = %i[sort_submenu study_submenu].include?(actions[index])

        row_content = if has_submenu
                        " #{item.to_s.ljust([inner.width - 3, 0].max)}> "
                      else
                        " #{item.to_s.ljust(inner.width - 1)}"
                      end

        span = RatatuiRuby::Text::Span.new(
          content: row_content,
          style: style
        )

        RatatuiRuby::Text::Line.new(spans: [span])
      end
    end

    paragraph = RatatuiRuby::Widgets::Paragraph.new(
      text: lines,
      wrap: false
    )

    frame.render_widget(paragraph, inner)

    # Teken het Study-submenu indien geopend.
    submenu_items = popup_data[:submenu_items] || []

    return if submenu_items.empty?

    submenu_x = x + width - 1
    submenu_y = y + 1 + popup_data[:selected_index].to_i
    submenu_width = submenu_items.map { |item| Unicode::DisplayWidth.of(item.to_s) }.max + 4
    submenu_height = submenu_items.length + 2

    submenu_x = x - submenu_width + 1 if submenu_x + submenu_width > frame.area.width

    submenu_x = [[submenu_x, 0].max, frame.area.width - submenu_width].min
    submenu_y = [[submenu_y, 0].max, frame.area.height - submenu_height].min

    popup_data[:submenu_x] = submenu_x
    popup_data[:submenu_y] = submenu_y
    popup_data[:submenu_width] = submenu_width
    popup_data[:submenu_height] = submenu_height

    submenu_area = RatatuiRuby::Layout::Rect.new(
      submenu_x, submenu_y,
      submenu_width, submenu_height
    )

    submenu_block = RatatuiRuby::Widgets::Block.new(
      title: '',
      border_style: {
        fg: AppConfig.settings.theme_item(:window_border),
        bg: AppConfig.settings.theme_item(:background)
      },
      style: {
        bg: AppConfig.settings.theme_item(:background)
      },
      borders: [:all],
      border_type: AppConfig.settings.corner
    )

    frame.render_widget(RatatuiRuby::Widgets::Clear.new, submenu_area)
    frame.render_widget(submenu_block, submenu_area)

    submenu_inner = submenu_block.inner(submenu_area)
    submenu_selected = popup_data[:submenu_selected_index].to_i
    submenu_hovered = popup_data[:submenu_hovered] == true

    submenu_lines = submenu_items.each_with_index.map do |item, index|
      style = if submenu_hovered && index == submenu_selected
                {
                  fg: AppConfig.settings.theme_item(:foreground),
                  bg: AppConfig.settings.theme_item(:selection_background),
                  modifiers: []
                }
              else
                {
                  fg: AppConfig.settings.theme_item(:foreground),
                  bg: AppConfig.settings.theme_item(:background)
                }
              end

      item_field = RatinField.new
      item_field.text = item.to_s
      item_is_rtl = popup_data[:submenu_rtl] == true && item_field.direction == :rtl

      item_content = if item_is_rtl
                       visual_text = item_field.visual_layout.map { |part| part[:char] }.join
                       padding = [
                         submenu_inner.width - Unicode::DisplayWidth.of(visual_text) - 1, 0
                       ].max
                       "#{' ' * padding}\u2066#{visual_text}\u2069 "
                     else
                       " #{item.to_s.ljust(submenu_inner.width - 1)}"
                     end

      RatatuiRuby::Text::Line.new(
        spans: [
          RatatuiRuby::Text::Span.new(
            content: item_content,
            style: style
          )
        ]
      )
    end

    submenu_paragraph = RatatuiRuby::Widgets::Paragraph.new(
      text: submenu_lines,
      wrap: false
    )

    frame.render_widget(submenu_paragraph, submenu_inner)
  end

  def self.calculate_help_scroll_layout(frame, popup_data, message_rows, footer_rows)
    footer_height = footer_rows.length

    # Include the blank line between the content and footer
    # mee in de berekening van de benodigde popuphoogte.
    layout_rows = message_rows + [''] + footer_rows

    # First determine the available space without a scrollbar.
    dimensions = calculate_text_popup_dimensions(
      frame,
      popup_data,
      layout_rows,
      reserve_scrollbar: false
    )

    message_visual_rows = build_text_popup_visual_rows(
      message_rows,
      dimensions[:text_width]
    )

    visible_height_inside = dimensions[:visible_height_inside]

    # Non-scrollable help screens keep one blank line
    # tussen de inhoud en de vaste footer.
    height_without_more = [
      visible_height_inside - footer_height - 1,
      1
    ].max

    needs_scroll = message_visual_rows.length > height_without_more
    show_more = needs_scroll

    if needs_scroll
      # The scrollbar narrows the text area, so wrap the text again.
      dimensions = calculate_text_popup_dimensions(
        frame,
        popup_data,
        layout_rows,
        reserve_scrollbar: true
      )

      message_visual_rows = build_text_popup_visual_rows(
        message_rows,
        dimensions[:text_width]
      )

      visible_height_inside = dimensions[:visible_height_inside]

      # Text rows + indicator + one blank line + fixed footer.
      scrollable_height = [
        visible_height_inside - footer_height - 2,
        1
      ].max
    else
      scrollable_height = height_without_more
    end

    # max_scroll gebruikt uitsluitend echte tekstregels.
    max_scroll = [
      message_visual_rows.length - scrollable_height,
      0
    ].max

    {
      dimensions: dimensions,
      message_visual_rows: message_visual_rows,
      visible_height_inside: visible_height_inside,
      footer_height: footer_height,
      scrollable_height: scrollable_height,
      max_scroll: max_scroll,
      show_scrollbar: max_scroll.positive?,
      show_more: show_more && max_scroll.positive?
    }
  end

  def self.render_text_popup_content(
    frame,
    text_area,
    visual_rows,
    alignment,
    scroll_y,
    popup_data = nil,
    footer_visual_rows = [],
    scrollable_height = nil,
    max_scroll = 0,
    show_more = false
  )
    settings_lines = popup_data && popup_data[:settings_lines]

    # Center manually wrapped rows against the actual drawable width. Ratatui
    # Ruby's paragraph centering can leave the first wrapped chunks flush-left.
    if alignment == :center && !settings_lines
      row_width = [text_area.width - 2, 1].max
      visual_rows.each do |visual_row|
        # wrap_popup_row pads split rows to the full width; discard that
        # trailing filler before measuring so the visible text can be centered.
        row_text = visual_row[:text].to_s.gsub(/ +(?=\u2069)/, '')
        visible_text = row_text.gsub(/[\u200E\u200F\u2066-\u2069]/, '')
        left_padding = [(row_width - Unicode::DisplayWidth.of(visible_text)) / 2, 0].max
        visual_row[:text] = row_text.sub(/\A\u2066/) do |isolate_start|
          isolate_start + (' ' * left_padding)
        end
      end
      alignment = :left
    end


    lines = visual_rows.map do |visual_row|
      # FIX: Niet meer opnieuw door visual_text halen, dat is al gebeurd in wrap_popup_row!
      row = visual_row[:text]

      if row.empty?
        RatatuiRuby::Text::Line.new(spans: [])
      else
        span = RatatuiRuby::Text::Span.new(
          content: row,
          style: {
            fg: AppConfig.settings.theme_item(:foreground),
            bg: AppConfig.settings.theme_item(:background)
          }
        )

        RatatuiRuby::Text::Line.new(
          spans: [span]
        )
      end
    end

    footer_lines = footer_visual_rows.map do |visual_row|
      row = visual_row[:text].to_s.gsub(/ +(?=\u2069)/, '')

      span = RatatuiRuby::Text::Span.new(
        content: row,
        style: {
          fg: AppConfig.settings.theme_item(:foreground),
          bg: AppConfig.settings.theme_item(:background),
          modifiers: [:dim]
        }
      )

      RatatuiRuby::Text::Line.new(
        spans: [span]
      )
    end

    content_width = [text_area.width - 2, 1].max

    block_width = 26
    left_padding =
      if settings_lines
        [(content_width - block_width) / 2, 0].max
      else
        0
      end

    text_x = text_area.x + 1 + left_padding

    text_width = [
      text_area.width - 2 - left_padding,
      1
    ].max

    # ============================================================
    # HELP
    # ============================================================
    if popup_data && %i[help study_session_help].include?(popup_data[:type])
      actual_scrollable_height = [scrollable_height.to_i, 1].max

      scrollable_region = RatatuiRuby::Layout::Rect.new(
        text_x,
        text_area.y,
        text_width,
        actual_scrollable_height
      )

      popup_data[:mouse_scroll_region] = {
        x: text_x,
        y: text_area.y,
        width: text_width,
        height: actual_scrollable_height
      }

      popup_data[:mouse_help_topic_rows] = []

      if popup_data[:type] == :help &&
         popup_data[:message].to_s ==
         AppConfig.settings.language_string(:help_main).to_s

        visual_rows.each_with_index do |visual_row, index|
          clean_text = visual_row[:text].to_s
                                        .gsub(/[\u2066\u2069\u200E\u200F]/, '')
                                        .strip

          match = clean_text.match(/\A([1-9])\s*:/)
          next unless match

          visible_index = index - scroll_y.to_i
          next if visible_index.negative?
          next if visible_index >= actual_scrollable_height

          popup_data[:mouse_help_topic_rows] << {
            number: match[1],
            x: text_x,
            y: text_area.y + visible_index,
            width: text_width
          }
        end
      end

      paragraph = RatatuiRuby::Widgets::Paragraph.new(
        text: lines,
        # Help text starts one cell inside the popup's content border.
        # Wrapped lines are sized to fill the available text width, so left
        # alignment keeps the widest line one cell from both side borders.
        alignment: :left,
        wrap: false,
        scroll: [scroll_y.to_i, 0]
      )

      frame.render_widget(paragraph, scrollable_region)

      status_y = text_area.y + actual_scrollable_height

      if show_more && max_scroll.to_i.positive?
        percentage = if scroll_y.to_i >= max_scroll.to_i
                       100
                     else
                       ((scroll_y.to_f / max_scroll.to_f) * 100).round
                     end

        percentage = [[percentage, 0].max, 100].min
        more_text = "   --More--(#{percentage}%)"

        more_span = RatatuiRuby::Text::Span.new(
          content: more_text,
          style: {
            fg: AppConfig.settings.theme_item(:foreground),
            bg: AppConfig.settings.theme_item(:background)
          }
        )

        more_line = RatatuiRuby::Text::Line.new(spans: [more_span])

        more_region = RatatuiRuby::Layout::Rect.new(text_x, status_y, text_width, 1)
        frame.render_widget(RatatuiRuby::Widgets::Paragraph.new(text: [more_line], alignment: :left, wrap: false),
                            more_region)
      end

      fixed_footer_y = text_area.bottom - footer_lines.length
      popup_data[:mouse_hint_key_regions] = []

      footer_region = RatatuiRuby::Layout::Rect.new(
        text_x,
        fixed_footer_y,
        text_width,
        footer_lines.length
      )

      footer_visual_rows.each_with_index do |footer_row, index|
        set_popup_mouse_hint_key_regions(
          popup_data, footer_row[:text],
          { x: text_x, y: fixed_footer_y + index, width: text_width, height: 1 }
        )
      end
      footer_paragraph = RatatuiRuby::Widgets::Paragraph.new(text: footer_lines, alignment: :center, wrap: false)
      frame.render_widget(footer_paragraph, footer_region)
      return
    end

    # ============================================================
    # NIET-HELP POPUPS
    # ============================================================
    # Use the same paragraph alignment for alerts as for About and other
    # centered popups. Popup width already leaves one cell of padding on
    # both sides of the longest line.
    paragraph = RatatuiRuby::Widgets::Paragraph.new(
      text: lines,
      alignment: settings_lines ? :left : alignment,
      wrap: false,
      scroll: [0, 0]
    )

    if footer_lines.any?
      popup_data[:mouse_hint_key_regions] = [] if popup_data
      footer_width = [text_area.width - 2, 1].max
      footer_visual_rows.each do |visual_row|
        row_text = visual_row[:text].to_s.gsub(/ +(?=\u2069)/, '')
        visible_text = row_text.gsub(/[\u200E\u200F\u2066-\u2069]/, '')
        left_padding = [(footer_width - Unicode::DisplayWidth.of(visible_text)) / 2, 0].max
        visual_row[:text] = row_text.sub(/\A\u2066/) do |isolate_start|
          isolate_start + (' ' * left_padding)
        end
      end

      footer_lines = footer_visual_rows.map do |visual_row|
        span = RatatuiRuby::Text::Span.new(
          content: visual_row[:text].to_s,
          style: {
            fg: AppConfig.settings.theme_item(:foreground),
            bg: AppConfig.settings.theme_item(:background),
            modifiers: [:dim]
          }
        )
        RatatuiRuby::Text::Line.new(spans: [span])
      end

      # The final message row is the deliberate blank separator before the
      # hint. Reserve that row and the wrapped hint at the bottom of the box.
      separator_row = visual_rows.last&.dig(:text).to_s.empty?
      body_rows = separator_row ? visual_rows[0...-1] : visual_rows
      footer_height = [footer_lines.length, text_area.height].min
      body_height = [text_area.height - footer_height - 1, 0].max
      if body_height.positive?
        body_lines = lines.first(body_rows.length)
        body_region = RatatuiRuby::Layout::Rect.new(
          text_x,
          text_area.y,
          text_width,
          body_height
        )
        body_paragraph = RatatuiRuby::Widgets::Paragraph.new(
          text: body_lines,
          alignment: settings_lines ? :left : alignment,
          wrap: false,
          scroll: [0, 0]
        )
        frame.render_widget(body_paragraph, body_region)
      end

      footer_region = RatatuiRuby::Layout::Rect.new(
        text_x,
        text_area.y + text_area.height - footer_height,
        text_width,
        footer_height
      )

      footer_visual_rows.each_with_index do |footer_row, index|
        set_popup_mouse_hint_key_regions(
          popup_data, footer_row[:text],
          { x: text_x, y: footer_region.y + index, width: text_width, height: 1 }
        ) if popup_data
      end

      footer_paragraph = RatatuiRuby::Widgets::Paragraph.new(
        text: footer_lines,
        alignment: :left,
        wrap: false
      )

      frame.render_widget(
        footer_paragraph,
        footer_region
      )
    else
      frame.render_widget(paragraph, text_area)
    end

    nil
  end

  def self.calculate_help_scroll_metrics(
    frame,
    popup_data,
    rows,
    reserve_scrollbar: nil
  )
    terminal_width = frame.area.width
    terminal_height = frame.area.height

    longest_line_length = rows.map do |row|
      Unicode::DisplayWidth.of(row.to_s.gsub(/[\u200E\u200F\u2066-\u2069]/, ''))
    end.max || 1

    required_width = longest_line_length + 4

    full_width = [
      required_width,
      66,
      terminal_width - 2
    ].min

    # First determine whether scrolling is needed at all, without a scrollbar.
    scrollbar_width = 0

    text_width = [
      full_width - 4 - scrollbar_width,
      1
    ].max

    visual_rows = build_text_popup_visual_rows(
      rows,
      text_width
    )

    footer_visual_rows =
      if %i[help study_session_help].include?(popup_data[:type])
        visual_rows.select { |row| row[:footer] }
      else
        []
      end

    scrollable_visual_rows =
      if %i[help study_session_help].include?(popup_data[:type])
        visual_rows.reject { |row| row[:footer] }
      else
        visual_rows
      end

    needed_box_height =
      visual_rows.length + 2

    max_terminal_box_height = [
      terminal_height - 4,
      5
    ].max

    full_height =
      if %i[help study_session_help].include?(popup_data[:type])
        calculated =
          if needed_box_height <= max_terminal_box_height
            needed_box_height
          else
            max_terminal_box_height
          end

        [calculated, 5].max
      else
        [needed_box_height, 5].max
      end

    visible_height_inside = [
      full_height - 2,
      1
    ].max

    footer_height =
      if %i[help study_session_help].include?(popup_data[:type])
        footer_visual_rows.length
      else
        0
      end

    more_height =
      if %i[help study_session_help].include?(popup_data[:type]) &&
         scrollable_visual_rows.length > 0
        2
      else
        0
      end

    scrollable_height = [
      visible_height_inside -
        footer_height -
        more_height,
      1
    ].max

    max_scroll = [
      scrollable_visual_rows.length -
        scrollable_height,
      0
    ].max

    show_scrollbar =
      %i[help study_session_help].include?(popup_data[:type]) &&
      max_scroll > 0

    # If a scrollbar is needed, the text column becomes one
    # character narrower, which may change wrapping.
    if show_scrollbar
      scrollbar_width = 1

      text_width = [
        full_width - 4 - scrollbar_width,
        1
      ].max

      visual_rows = build_text_popup_visual_rows(
        rows,
        text_width
      )

      footer_visual_rows =
        visual_rows.select { |row| row[:footer] }

      scrollable_visual_rows =
        visual_rows.reject { |row| row[:footer] }

      needed_box_height =
        visual_rows.length + 2

      full_height =
        if %i[help study_session_help].include?(popup_data[:type])
          calculated =
            if needed_box_height <= max_terminal_box_height
              needed_box_height
            else
              max_terminal_box_height
            end

          [calculated, 5].max
        else
          [needed_box_height, 5].max
        end

      visible_height_inside = [
        full_height - 2,
        1
      ].max

      footer_height =
        footer_visual_rows.length

      scrollable_height = [
        visible_height_inside -
          footer_height -
          2,
        1
      ].max

      max_scroll = [
        scrollable_visual_rows.length -
          scrollable_height,
        0
      ].max
    end

    {
      full_width: full_width,
      full_height: full_height,
      text_width: text_width,
      visible_height_inside: visible_height_inside,
      scrollbar_width: scrollbar_width,
      visual_rows: visual_rows,
      footer_visual_rows: footer_visual_rows,
      scrollable_visual_rows: scrollable_visual_rows,
      footer_height: footer_height,
      scrollable_height: scrollable_height,
      max_scroll: max_scroll,
      show_scrollbar: show_scrollbar
    }
  end

  def self.render_text_popup_scrollbar(
    frame,
    popup_area,
    visible_height_inside,
    total_visual_lines,
    show_scrollbar,
    scroll_y,
    max_scroll
  )
    return unless show_scrollbar
    return if total_visual_lines <= visible_height_inside

    active_border_color =
      AppConfig.settings.theme_item(:window_border)

    background_color =
      AppConfig.settings.theme_item(:background)

    full_height = popup_area.height.to_i
    rail_height = [full_height - 2, 1].max

    # De thumb kan nooit hoger zijn dan de rail zelf.
    calculated_thumb_height = (
      (visible_height_inside.to_f / total_visual_lines) * rail_height
    ).round

    thumb_height = [
      [calculated_thumb_height, 1].max,
      rail_height
    ].min

    scroll_ratio =
      if max_scroll.to_i.positive?
        scroll_y.to_f / max_scroll.to_f
      else
        0.0
      end

    available_track_space = [
      rail_height - thumb_height,
      0
    ].max

    thumb_start_y = (
      scroll_ratio * available_track_space
    ).round

    scrollbar_lines = rail_height.times.map do |current_line_idx|
      thumb =
        current_line_idx >= thumb_start_y &&
        current_line_idx < thumb_start_y + thumb_height

      symbol = thumb ? '┆' : '│'

      span = RatatuiRuby::Text::Span.new(
        content: symbol,
        style: {
          fg: active_border_color,
          bg: background_color
        }
      )

      RatatuiRuby::Text::Line.new(spans: [span])
    end

    # BELANGRIJK:
    # popup_area.x + popup_area.width - 1 is de buitenste rechterborder.
    # Therefore, place the scrollbar one column to the left, inside the border.
    scrollbar_region = RatatuiRuby::Layout::Rect.new(
      popup_area.x + popup_area.width - 1,
      popup_area.y + 1,
      1,
      rail_height
    )

    scrollbar_paragraph = RatatuiRuby::Widgets::Paragraph.new(
      text: scrollbar_lines,
      alignment: :left
    )

    frame.render_widget(
      scrollbar_paragraph,
      scrollbar_region
    )
  end

  def self.draw_form_popup(frame, popup_data, keyboard_layout = nil)
    settings = AppConfig.settings
    fields = popup_data[:fields] || {}
    field_keys = fields.keys
    popup_data[:mouse_form_field_regions] = []

    if field_keys.include?(:query)
      is_replace = field_keys.include?(:replace)
      has_all_checkbox = field_keys.include?(:global) # Gecreëerd door de tabel-focus

      popup_data[:title] = if popup_data[:search_context] == :verbs
                             is_replace ? settings.language_string(:search_and_replace_title_verbs) : settings.language_string(:search_title_verbs)
                           elsif has_all_checkbox
                             is_replace ? settings.language_string(:search_and_replace_title_table) : settings.language_string(:search_title_table)
                           else
                             is_replace ? settings.language_string(:search_and_replace_title_tree) : settings.language_string(:search_title_tree)
                           end
    end

    focus = popup_data[:form_focus] || field_keys.first

    is_search_or_replace = field_keys.include?(:query)
    has_replace          = field_keys.include?(:replace)
    has_name_field       = field_keys.include?(:name)
    has_language_field   = field_keys.include?(:language)

    readonly_fields = Array(popup_data[:readonly_fields])
    form_spacer_count = Array(popup_data[:form_spacer_before]).length
    field_labels = popup_data[:field_labels] || {}
    popup_height = calculate_form_popup_height(field_keys, is_search_or_replace, has_replace, has_name_field,
                                               readonly_fields.length + form_spacer_count, has_language_field,
                                               (popup_data[:form_heading] ? 2 : 0))
    popup_area = calculate_centered_rect(frame.area, 70, popup_height)

    set_popup_mouse_close_region(popup_data, popup_area)

    contents_block = build_form_popup_block(popup_data, keyboard_layout)

    frame.render_widget(RatatuiRuby::Widgets::Clear.new, popup_area)
    frame.render_widget(contents_block, popup_area)
    render_form_popup_titlebar(frame, popup_area, popup_data, keyboard_layout)

    inner_area = contents_block.inner(popup_area)
    content_area = calculate_form_popup_content_area(inner_area)
    active_text = settings.theme_item(:foreground)

    hint_chunk =
      if is_search_or_replace
        render_search_replace_form(frame, content_area, fields, focus, has_replace, active_text, popup_data)
      else
        render_standard_form(frame, content_area, fields, field_keys, focus, active_text, popup_data)
      end
    render_form_popup_hint(frame, hint_chunk, popup_data)
    render_cloudflare_heading_tooltip(frame, popup_data) if popup_data[:cloudflare_tooltip_visible]
  end

  def self.calculate_form_popup_height(field_keys, is_search_or_replace, has_replace, has_name_field,
                                       readonly_fields_count = 0, has_language_field = false, field_labels_count = 0)
    if is_search_or_replace
      has_replace ? 8 : 7
    elsif readonly_fields_count.positive?
      [field_keys.length + readonly_fields_count + field_labels_count + 4, 6].max
    elsif has_name_field || has_language_field
      # Reserve exactly one row per field, one spacer, one hint, and borders.
      [field_keys.length + field_labels_count + 4, 5].max
    else
      # Reserve one row per field, optional labels, one spacer row, one hint row, and borders.
      [field_keys.length + field_labels_count + 4, 6].max
    end
  end

  def self.build_form_popup_block(popup_data, keyboard_layout = nil)
    RatatuiRuby::Widgets::Block.new(
      title: popup_data[:title_bold] ? '' : " #{popup_data[:title]} ",
      title_style: {
        fg: AppConfig.settings.theme_item(:window_title),
        bg: AppConfig.settings.theme_item(:background),
        modifiers: popup_data[:title_bold] ? [:bold] : []
      },
      border_style: {
        fg: AppConfig.settings.theme_item(:window_border),
        bg: AppConfig.settings.theme_item(:background)
      },
      style: {
        bg: AppConfig.settings.theme_item(:background)
      },
      borders: [:all],
      border_type: AppConfig.settings.corner
    )
  end

  def self.render_form_popup_titlebar(frame, popup_area, popup_data, keyboard_layout)
    settings = AppConfig.settings
    background = settings.theme_item(:background)
    title_style = { fg: settings.theme_item(:window_title), bg: background }
    border_style = { fg: settings.theme_item(:window_border), bg: background }

    spans = []
    show_input_indicators = popup_data[:show_input_indicators] == true && !keyboard_layout.to_s.empty?
    if show_input_indicators
      spans << RatatuiRuby::Text::Span.new(
        content: " ⌨ #{keyboard_layout} | ",
        style: title_style
      )
    end
    close_indicator = show_input_indicators ? '× ' : ' × '
    spans << RatatuiRuby::Text::Span.new(content: close_indicator, style: border_style)

    frame.render_widget(
      RatatuiRuby::Widgets::Paragraph.new(
        text: RatatuiRuby::Text::Line.new(spans: spans),
        alignment: :right,
        wrap: false
      ),
      RatatuiRuby::Layout::Rect.new(
        popup_area.x + 1,
        popup_area.y,
        [popup_area.width - 2, 0].max,
        1
      )
    )
  end

  def self.calculate_form_popup_content_area(inner_area)
    padded_chunks = RatatuiRuby::Layout::Layout.split(
      inner_area, direction: :horizontal,
                  constraints: [
                    RatatuiRuby::Layout::Constraint.length(1),
                    RatatuiRuby::Layout::Constraint.min(1),
                    RatatuiRuby::Layout::Constraint.length(1)
                  ]
    )
    padded_chunks[1]
  end

  def self.render_search_replace_form(frame, content_area, fields, focus, has_replace, active_text, popup_data)
    constraints = []
    constraints << RatatuiRuby::Layout::Constraint.length(1) # Query veld
    constraints << RatatuiRuby::Layout::Constraint.length(1) if has_replace # Replace veld
    constraints << RatatuiRuby::Layout::Constraint.length(1) # Lege regel witruimte
    constraints << RatatuiRuby::Layout::Constraint.length(1) # Checkboxes rij
    constraints << RatatuiRuby::Layout::Constraint.length(1) # Witruimte voor de hint
    constraints << RatatuiRuby::Layout::Constraint.length(1) # Hint tekstregel

    form_chunks = RatatuiRuby::Layout::Layout.split(content_area, direction: :vertical, constraints: constraints)
    current_chunk_idx = 0

    render_single_input_field(frame, form_chunks[current_chunk_idx], fields[:query], :query == focus, :query, popup_data)
    current_chunk_idx += 1

    if has_replace
      render_single_input_field(frame, form_chunks[current_chunk_idx], fields[:replace], :replace == focus, :replace, popup_data)
      current_chunk_idx += 1
    end

    current_chunk_idx += 1

    if fields.key?(:case_sensitive) || fields.key?(:regex) || fields.key?(:ignore_accents) || fields.key?(:global)
      current_chunk_idx = render_search_replace_checkboxes(frame, form_chunks, current_chunk_idx, fields, focus,
                                                           active_text, popup_data)
    end

    current_chunk_idx += 1
    form_chunks[current_chunk_idx]
  end

  def self.render_search_replace_checkboxes(frame, form_chunks, current_chunk_idx, fields, focus, active_text, popup_data)
    settings = AppConfig.settings

    definitions = [
      [:case_sensitive, settings.language_string(:search_case_sensitive)],
      [:regex, settings.language_string(:search_regex)],
      [:ignore_accents, settings.language_string(:search_ignore_accents)],
      [:global, settings.language_string(:search_all)]
    ].select { |key, _label| fields[key] }

    constraints = []
    definitions.each_with_index do |(_key, label), index|
      constraints << RatatuiRuby::Layout::Constraint.length(4 + label.length)
      constraints << RatatuiRuby::Layout::Constraint.length(2) if index < definitions.length - 1
    end
    constraints << RatatuiRuby::Layout::Constraint.min(1)

    horizontal_chunks = RatatuiRuby::Layout::Layout.split(
      form_chunks[current_chunk_idx], direction: :horizontal, constraints: constraints
    )
    current_chunk_idx += 1

    popup_data[:mouse_checkbox_regions] = []

    definitions.each_with_index do |(f_key, label), index|
      field_obj = fields[f_key]
      is_focused = (f_key == focus)
      char_inside = field_obj.checked ? 'x' : ' '
      spans = []

      if is_focused
        spans << RatatuiRuby::Text::Span.new(content: "[#{char_inside}]",
                                             style: { fg: settings.theme_item(:cursor_text),
                                                      bg: settings.theme_item(:cursor_color),
                                                      modifiers: [] })
        spans << RatatuiRuby::Text::Span.new(content: " #{label}",
                                             style: { fg: active_text,
                                                      bg: settings.theme_item(:background),
                                                      modifiers: [] })
      else
        spans << RatatuiRuby::Text::Span.new(content: "[#{char_inside}] #{label}",
                                             style: { fg: active_text,
                                                      bg: settings.theme_item(:background) })
      end

      checkbox_area = horizontal_chunks[index * 2]
      popup_data[:mouse_checkbox_regions] << {
        key: f_key, x: checkbox_area.x, y: checkbox_area.y,
        width: checkbox_area.width, height: checkbox_area.height
      }
      frame.render_widget(
        RatatuiRuby::Widgets::Paragraph.new(text: RatatuiRuby::Text::Line.new(spans),
                                            alignment: :left), checkbox_area
      )
    end

    current_chunk_idx
  end

  def self.render_standard_form(frame, content_area, fields, field_keys, focus, active_text, popup_data)
    readonly_fields = Array(popup_data[:readonly_fields])
    spacer_before = Array(popup_data[:form_spacer_before])
    constraints = []
    constraints << RatatuiRuby::Layout::Constraint.length(1) if popup_data[:form_heading]
    constraints << RatatuiRuby::Layout::Constraint.length(1) if popup_data[:form_heading]
    readonly_fields.each { constraints << RatatuiRuby::Layout::Constraint.length(1) }
    field_labels = popup_data[:field_labels] || {}
    field_keys.each do |field_key|
      constraints << RatatuiRuby::Layout::Constraint.length(1) if spacer_before.include?(field_key)
      constraints << RatatuiRuby::Layout::Constraint.length(1)
    end
    constraints << RatatuiRuby::Layout::Constraint.length(1)
    constraints << RatatuiRuby::Layout::Constraint.length(1)

    form_chunks = RatatuiRuby::Layout::Layout.split(content_area, direction: :vertical, constraints: constraints)
    readonly_fields.each_with_index do |field, index|
      render_readonly_form_field(frame, form_chunks[index], field)
    end
    popup_data[:mouse_checkbox_regions] = []
    render_form_heading(frame, indent_form_chunk(form_chunks[readonly_fields.length]), popup_data[:form_heading], popup_data) if popup_data[:form_heading]
    chunk_index = readonly_fields.length + (popup_data[:form_heading] ? 2 : 0)
    field_keys.each do |field_key|
      chunk_index += 1 if spacer_before.include?(field_key)
      field = fields[field_key]
      if field_labels.key?(field_key)
        label_width = field_labels.values.map { |label| Unicode::DisplayWidth.of(label.to_s) }.max
        row = indent_form_chunk(form_chunks[chunk_index])
        label_chunk = RatatuiRuby::Layout::Rect.new(row.x, row.y, label_width, row.height)
        input_chunk = RatatuiRuby::Layout::Rect.new(
          row.x + label_width + 1, row.y, [row.width - label_width - 1, 0].max, row.height
        )
        render_form_field_label(frame, label_chunk, field_labels[field_key], label_width)
        render_single_input_field(frame, input_chunk, field, field_key == focus, field_key, popup_data)
      elsif field.respond_to?(:checked?)
        render_form_checkbox(frame, form_chunks[chunk_index], field, field_key == focus, field_key, popup_data)
      else
        render_single_input_field(frame, form_chunks[chunk_index], field, field_key == focus,
                                  field_key, popup_data)
      end
      chunk_index += 1
    end
    form_chunks.last
  end

  def self.render_form_heading(frame, chunk, heading, popup_data = nil)
    settings = AppConfig.settings
    heading_style = {
      fg: settings.theme_item(:foreground),
      bg: settings.theme_item(:background),
      modifiers: [:bold]
    }
    spans = [
      RatatuiRuby::Text::Span.new(content: heading.to_s, style: heading_style)
    ]
    if popup_data && heading.to_s == 'Cloudflare'
      info_symbol = 'ⓘ'
      heading_width = Unicode::DisplayWidth.of(heading.to_s)
      popup_data[:mouse_form_heading_region] = {
        x: chunk.x + heading_width + 1,
        y: chunk.y,
        width: [Unicode::DisplayWidth.of(info_symbol), 2].max,
        height: 1
      }
      spans << RatatuiRuby::Text::Span.new(content: ' ', style: heading_style)
      info_style = if popup_data[:form_focus] == :cloudflare_info
                      {
                        fg: settings.theme_item(:cursor_text),
                        bg: settings.theme_item(:cursor_color),
                        modifiers: []
                      }
                    else
                      heading_style
                    end
      info_width = Unicode::DisplayWidth.of(info_symbol)
      info_content = info_symbol + (' ' * [2 - info_width, 0].max)
      spans << RatatuiRuby::Text::Span.new(content: info_content, style: info_style)
    end
    line = RatatuiRuby::Text::Line.new(spans: spans)
    frame.render_widget(RatatuiRuby::Widgets::Paragraph.new(text: line, wrap: false), chunk)
  end

  def self.render_cloudflare_heading_tooltip(frame, popup_data)
    settings = AppConfig.settings
    region = popup_data[:mouse_form_heading_region]
    return unless region

    tooltip_text = [
      AppConfig.settings.language_string(:cloudflare_worker_tooltip)
    ]
    width = [tooltip_text.map { |line| Unicode::DisplayWidth.of(line) }.max + 2, 1].max
    width = [width, frame.area.width - 2].min
    height = tooltip_text.length + 2
    x = [[region[:x] + region[:width] + 1, frame.area.x].max, frame.area.x + frame.area.width - width].min
    y = [[region[:y], frame.area.y].max, frame.area.y + frame.area.height - height].min
    area = RatatuiRuby::Layout::Rect.new(x, y, width, height)
    block = RatatuiRuby::Widgets::Block.new(
      border_style: {
        fg: settings.theme_item(:foreground),
        bg: settings.theme_item(:background),
        modifiers: [:dim]
      },
      style: {
        bg: settings.theme_item(:background),
        modifiers: [:dim]
      },
      borders: [:all],
      border_type: settings.corner
    )
    lines = tooltip_text.map do |content|
      RatatuiRuby::Text::Line.new(spans: [
        RatatuiRuby::Text::Span.new(content: content, style: {
          fg: settings.theme_item(:foreground),
          bg: settings.theme_item(:background),
          modifiers: [:dim]
        })
      ])
    end
    frame.render_widget(RatatuiRuby::Widgets::Clear.new, area)
    frame.render_widget(
      RatatuiRuby::Widgets::Paragraph.new(text: lines, block: block, wrap: false),
      area
    )
  end

  def self.indent_form_chunk(chunk, indentation = 0)
    width = [chunk.width - indentation, 0].max
    RatatuiRuby::Layout::Rect.new(chunk.x + indentation, chunk.y, width, chunk.height)
  end

  def self.render_form_field_label(frame, chunk, label, width)
    settings = AppConfig.settings
    line = RatatuiRuby::Text::Line.new(spans: [
      RatatuiRuby::Text::Span.new(content: label.to_s, style: {
        fg: settings.theme_item(:foreground),
        bg: settings.theme_item(:background)
      })
    ])
    frame.render_widget(RatatuiRuby::Widgets::Paragraph.new(text: line, alignment: :left, wrap: false), chunk)
  end

  def self.render_form_checkbox(frame, chunk, checkbox, is_focused, field_key, popup_data)
    settings = AppConfig.settings
    checked = checkbox.checked? ? 'x' : ' '
    checkbox_style = if is_focused
                       { fg: settings.theme_item(:cursor_text), bg: settings.theme_item(:cursor_color) }
                     else
                       { fg: settings.theme_item(:foreground), bg: settings.theme_item(:background) }
                     end
    label_style = {
      fg: settings.theme_item(:foreground),
      bg: settings.theme_item(:background)
    }
    spans = [
      RatatuiRuby::Text::Span.new(content: "[#{checked}]", style: checkbox_style),
      RatatuiRuby::Text::Span.new(content: " #{checkbox.label}", style: label_style)
    ]
    popup_data[:mouse_checkbox_regions] << {
      key: field_key, x: chunk.x, y: chunk.y, width: 3, height: chunk.height
    }
    frame.render_widget(
      RatatuiRuby::Widgets::Paragraph.new(text: RatatuiRuby::Text::Line.new(spans), alignment: :left),
      chunk
    )
  end

  def self.render_readonly_form_field(frame, chunk, field)
    settings = AppConfig.settings
    value = field[:value].to_s
    line = RatatuiRuby::Text::Line.new(spans: [
      RatatuiRuby::Text::Span.new(content: value, style: {
        fg: settings.theme_item(:foreground), bg: settings.theme_item(:background), modifiers: [:dim]
      })
    ])
    frame.render_widget(RatatuiRuby::Widgets::Paragraph.new(text: line, wrap: false), chunk)
  end

  def self.render_form_popup_hint(frame, hint_chunk, popup_data)
    hint_text = @active_focus == :table ? AppConfig.settings.language_string(:hint) : AppConfig.settings.language_string(:alert_cancel_ok)
    popup_data[:mouse_hint_key_regions] = []
    set_popup_mouse_hint_key_regions(
      popup_data, hint_text,
      { x: hint_chunk.x, y: hint_chunk.y, width: hint_chunk.width, height: hint_chunk.height }
    )
    hint_p = RatatuiRuby::Widgets::Paragraph.new(
      text: hint_text,
      alignment: :center, style: { fg: AppConfig.settings.theme_item(:foreground),
                                   bg: AppConfig.settings.theme_item(:background), modifiers: [:dim] }
    )
    frame.render_widget(hint_p, hint_chunk)
  end

  def self.render_single_input_field(frame, chunk, field_obj, is_focused, field_key, popup_data)
    return unless field_obj

    field_block = RatatuiRuby::Widgets::Block.new(
      title: '',
      title_style: {},
      borders: [:none]
    )

    frame.render_widget(field_block, chunk)
    field_inner_area = field_block.inner(chunk)

    field_obj.set_editor_focus(is_focused)

    popup_data[:mouse_form_field_regions] ||= []
    popup_data[:mouse_form_field_regions] << {
      key: field_key, x: field_inner_area.x, y: field_inner_area.y,
      width: field_inner_area.width, height: field_inner_area.height
    }

    field_obj.render_to_frame(
      frame,
      field_inner_area,
      alignment: input_field_alignment(field_obj)
    )
  end

  def self.render_inactive_input_field(frame, field_inner_area, field_obj, has_text)
    display_text = if has_text
                     field_obj.visual_layout.map { |item| item[:char] }.join
                   else
                     placeholder = (field_obj.placeholder || '').to_s
                     placeholder_field = RatinField.new(direction: field_obj.detect_direction(placeholder))
                     placeholder_field.text = placeholder
                     placeholder_field.visual_text
                   end

    text_modifiers = has_text ? [] : [:dim]

    max_width = [field_inner_area.width.to_i, 1].max
    clusters = display_text.gsub(/[\u2066\u2069]/, '').grapheme_clusters

    # FIX: Gebruik Unicode::DisplayWidth voor het inactieve invoerveld
    if Unicode::DisplayWidth.of(display_text) > max_width
      is_rtl = input_field_alignment(field_obj) == :right
      target_space = [max_width - 1, 0].max

      if is_rtl
        # ◄── RTL: Restant opvullen
        retained_clusters = []
        current_width = 0
        clusters.reverse_each do |cluster|
          w = Unicode::DisplayWidth.of(cluster)
          break if current_width + w > target_space

          retained_clusters.unshift(cluster)
          current_width += w
        end
        padding_needed = target_space - current_width
        display_text = ' ' * padding_needed + "…#{retained_clusters.join}"
      else
        # ──► LTR: Restant opvullen vóór de '…'
        retained_clusters = []
        current_width = 0
        clusters.each do |cluster|
          w = Unicode::DisplayWidth.of(cluster)
          break if current_width + w > target_space

          retained_clusters << cluster
          current_width += w
        end
        padding_needed = target_space - current_width
        display_text = "#{retained_clusters.join}" + ' ' * padding_needed + '…'
      end
    end

    content_string =
      if has_text
        "\u2066#{display_text}\u2069"
      else
        "\u200E#{display_text}"
      end

    line = RatatuiRuby::Text::Line.new(
      spans: [
        RatatuiRuby::Text::Span.new(
          content: content_string,
          style: {
            fg: AppConfig.settings.theme_item(:foreground),
            bg: AppConfig.settings.theme_item(:background),
            modifiers: text_modifiers
          }
        )
      ]
    )

    frame.render_widget(
      RatatuiRuby::Widgets::Paragraph.new(text: line, alignment: input_field_alignment(field_obj)),
      field_inner_area
    )
  end

  def self.render_empty_active_input_field(frame, field_inner_area, field_obj)
    settings = AppConfig.settings

    placeholder_text = field_obj.placeholder.to_s
    placeholder_chars = placeholder_text.chars

    # If the placeholder is accidentally empty, use a space for the cursor.
    first_char = placeholder_chars.shift || ' '
    rest_of_placeholder = placeholder_chars.join

    cursor_span = RatatuiRuby::Text::Span.new(
      content: first_char,
      style: {
        bg: settings.theme_item(:cursor_color).to_s,
        fg: settings.theme_item(:cursor_text).to_s,
        modifiers: []
      }
    )

    text_span = RatatuiRuby::Text::Span.new(
      content: rest_of_placeholder,
      style: { fg: settings.theme_item(:foreground),
               bg: settings.theme_item(:background), modifiers: [:dim] }
    )

    line = RatatuiRuby::Text::Line.new(spans: [cursor_span, text_span])
    frame.render_widget(RatatuiRuby::Widgets::Paragraph.new(text: line, alignment: input_field_alignment(field_obj)),
                        field_inner_area)

    # FIX: The hardware cursor call has been removed here.
    # De software-cursor (cursor_span) doet al al het werk viltstrak binnenshuis.
  end

  # render_active_input_field_with_text rendert die clusters met een LRM-prefix.
  # The actual search term is currently read from get_text, which returns the logical buffer.

  def self.render_active_input_field_with_text(frame, field_inner_area, field_obj)
    settings = AppConfig.settings
    width = [field_inner_area.width.to_i, 1].max

    cursor_visible = App.software_cursor.visible || field_obj.editor_cursor_visible?

    force_cursor_visible =
      !!field_obj.instance_variable_get(:@popup_force_cursor_visible)

    if force_cursor_visible
      cursor_visible = true

      field_obj.instance_variable_set(:@popup_force_cursor_visible, false) if App.software_cursor.visible
    end

    field_obj.instance_variable_set(:@popup_force_cursor_visible, false) if App.software_cursor.visible

    # Gebruik exact dezelfde visuele layout en cursorindex als display_value.
    layout = field_obj.editor_visual_layout
    cursor_index = field_obj.text.empty? ? 0 : field_obj.visual_cursor_item_index

    ranges = if field_obj.respond_to?(:selection_ranges)
               field_obj.selection_ranges
             else
               legacy_range = field_obj.selection_range
               legacy_range ? [legacy_range] : []
             end

    active_lang = settings.language
    is_handwritten = settings.handwritten?(active_lang)

    is_latin_or_common = lambda do |cluster|
      cluster.to_s.match?(/\A[\p{Latin}0-9\s[:punct:]]+\z/)
    end

    cells = layout.each_with_index.map do |item, idx|
      logical_index = item[:logical_index]
      logical_end = item[:logical_end]
      cluster = item[:char].to_s

      style = {
        fg: settings.theme_item(:foreground),
        bg: settings.theme_item(:background)
      }

      # Dezelfde selectiecontrole als RatinField#display_value.
      item_selected =
        !logical_index.nil? &&
        !logical_end.nil? &&
        ranges.any? do |selected_range|
          logical_index < selected_range[1] &&
            logical_end > selected_range[0]
        end

      if item_selected
        style[:bg] = settings.theme_item(:selection_background).to_s
        style[:fg] = settings.theme_item(:foreground).to_s
      end

      # Place the cursor directly on the visual text cluster.
      if idx == cursor_index && cursor_visible
        style[:bg] = settings.theme_item(:cursor_color).to_s
        style[:fg] = settings.theme_item(:cursor_text).to_s
        style[:modifiers] = []
      end

      style[:modifiers] = Array(style[:modifiers]) | [:italic] if is_handwritten && !is_latin_or_common.call(cluster)

      {
        char: cluster,
        style: style,
        logical_index: logical_index,
        width: item[:cell_width] || [Unicode::DisplayWidth.of(cluster), 1].max
      }
    end

    # Empty field: show the placeholder with the cursor on the first cluster.
    if field_obj.text.to_s.empty?
      placeholder_text = field_obj.placeholder.to_s
      placeholder_field = RatinField.new(direction: field_obj.detect_direction(placeholder_text))
      placeholder_field.text = placeholder_text
      placeholder_layout = placeholder_field.editor_visual_layout
      placeholder_layout = [{ char: ' ', logical_index: 0, logical_end: 1 }] if placeholder_layout.empty?

      # Anchor the placeholder cursor to its first logical character, not
      # its first letter. Some Russian labels begin with a digit (for example
      # "1-е лицо"), and the cursor must remain on that leading digit.
      first_character_index = placeholder_layout.index do |item|
        item[:logical_index] == 0
      end || 0

      cursor_style =
        if cursor_visible
          {
            fg: settings.theme_item(:cursor_text).to_s,
            bg: settings.theme_item(:cursor_color).to_s,
            modifiers: []
          }
        else
          {
            fg: settings.theme_item(:foreground).to_s,
            bg: settings.theme_item(:background).to_s,
            modifiers: [:dim]
          }
        end

      placeholder_style = {
        fg: settings.theme_item(:foreground).to_s,
        bg: settings.theme_item(:background).to_s,
        modifiers: [:dim]
      }

      cells = placeholder_layout.each_with_index.map do |item, index|
        cluster = item[:char].to_s
        {
          char: cluster,
          style: index == first_character_index ? cursor_style : placeholder_style,
          logical_index: nil,
          width: [Unicode::DisplayWidth.of(cluster), 1].max
        }
      end

      # The cells are already in FriBidi visual order; the cursor style stays
      # attached to the first logical letter (the rightmost Hebrew letter).
      cursor_index = first_character_index
    end

    # Defensieve fallback.
    if cells.empty?
      fallback_style =
        if cursor_visible
          {
            fg: settings.theme_item(:cursor_text).to_s,
            bg: settings.theme_item(:cursor_color).to_s,
            modifiers: []
          }
        else
          {
            fg: settings.theme_item(:foreground).to_s,
            bg: settings.theme_item(:background).to_s
          }
        end

      cells = [{
        char: ' ',
        style: fallback_style,
        logical_index: nil,
        width: 1
      }]

      cursor_index = 0
    end

    # As in display_value, add an empty cursor cell only when the cursor
    # is actually past the last text cluster.
    if !field_obj.text.to_s.empty? && cursor_index >= cells.length
      cursor_style =
        if cursor_visible
          {
            fg: settings.theme_item(:cursor_text).to_s,
            bg: settings.theme_item(:cursor_color).to_s,
            modifiers: []
          }
        else
          {
            fg: settings.theme_item(:foreground).to_s,
            bg: settings.theme_item(:background).to_s
          }
        end

      cells << {
        char: ' ',
        style: cursor_style,
        logical_index: field_obj.text.length,
        width: 1
      }

      cursor_index = cells.length - 1
    end

    # Cursorindex begrenzen.
    cursor_index = [[cursor_index, 0].max, cells.length - 1].min

    # Calculate the viewport in terminal cells. An empty RTL placeholder has
    # its cursor on the rightmost visual cell, so retain the visual tail.
    if field_obj.text.to_s.empty?
      start_index = [cells.length - width, 0].max
      visible_cells = cells[start_index..].to_a
      if start_index.positive? && width > 1
        ellipsis_cell = {
          char: '…',
          style: {
            fg: settings.theme_item(:foreground).to_s,
            bg: settings.theme_item(:background).to_s,
            modifiers: [:dim]
          },
          width: 1
        }
        visible_cells = [ellipsis_cell] + visible_cells.last(width - 1)
      elsif start_index.positive?
        visible_cells = [cells.last]
      end
    else
      start_index = cursor_index
      used_width = cells[cursor_index][:width]

      while start_index.positive?
        previous_width = cells[start_index - 1][:width]
        break if used_width + previous_width > width

        start_index -= 1
        used_width += previous_width
      end

      visible_cells = []
      visible_width = 0

      cells[start_index..].to_a.each do |cell|
        break if visible_width + cell[:width] > width

        visible_cells << cell
        visible_width += cell[:width]
      end
    end

    if visible_cells.empty?
      visible_cells = [{
        char: ' ',
        style: {
          fg: settings.theme_item(:foreground).to_s,
          bg: settings.theme_item(:background).to_s
        },
        width: 1
      }]
    end

    # Stabiele LTR-basislijn voor de reeds visueel gerangschikte clusters.
    spans = [
      RatatuiRuby::Text::Span.new(content: "\u200E", style: {})
    ]

    visible_cells.each do |cell|
      spans << RatatuiRuby::Text::Span.new(
        content: cell[:char],
        style: cell[:style] || {}
      )
    end

    line = RatatuiRuby::Text::Line.new(spans: spans)

    frame.render_widget(
      RatatuiRuby::Widgets::Paragraph.new(
        text: line,
        # Keep the empty-field cursor aligned with the placeholder direction.
        # For RTL placeholders the first logical character (and its cursor)
        # belongs at the right edge of the input area.
        alignment: input_field_alignment(field_obj),
        wrap: false
      ),
      field_inner_area
    )
  end

  def self.build_input_field_cells(
    layout,
    range,
    cursor_column,
    field_obj,
    cursor_visible
  )
    cells = []

    layout.each_with_index do |item, idx|
      logical_index = item[:logical_index]

      style = {
        fg: AppConfig.settings.theme_item(:foreground),
        bg: AppConfig.settings.theme_item(:background)
      }

      if idx == cursor_column && cursor_visible
        style[:bg] = AppConfig.settings.theme_item(:cursor_color).to_s
        style[:fg] = AppConfig.settings.theme_item(:cursor_text).to_s
        style[:modifiers] = []
      elsif logical_index &&
            range &&
            logical_index >= range[0] &&
            logical_index < range[1]

        style[:bg] = AppConfig.settings.theme_item(:selection_background).to_s
        style[:fg] = AppConfig.settings.theme_item(:foreground).to_s
      end

      cells << {
        char: item[:char], # Bevat nu letter + klinker onafscheidelijk samen!
        style: style,
        logical_index: logical_index,
        is_rtl: field_obj.rtl_char?(item[:char].chars.first)
      }
    end

    cells
  end

  def self.reverse_ghostty_input_cells(cells)
    # Alleen voor Ghostty voeren we de groeps-reversal uit tijdens het typen
    grouped_cells = []
    i = 0

    while i < cells.length
      is_rtl = cells[i][:is_rtl]
      j = i + 1
      j += 1 while j < cells.length && cells[j][:is_rtl] == is_rtl
      chunk_segment = cells[i...j]
      grouped_cells.concat(is_rtl ? chunk_segment.reverse : chunk_segment)
      i = j
    end

    grouped_cells
  end

  def self.render_input_field_viewport(frame, field_inner_area, cells, cursor_column, width)
    width = [width.to_i, 1].max
    cursor_column = [[cursor_column.to_i, 0].max, [cells.length - 1, 0].max].min

    start_column = [cursor_column - width + 1, 0].max
    max_start = [cells.length - width, 0].max
    start_column = [start_column, max_start].min

    visible_cells = cells.slice(start_column, width) || []

    settings = AppConfig.settings
    active_lang = settings.language
    is_handwritten = settings.handwritten?(active_lang)

    is_latin_or_common = lambda do |char|
      char.to_s.match?(/\A[\p{Latin}0-9\s[:punct:]]\z/)
    end

    # KOGELVRIJE EN SCHONE METHODE:
    # Eén LRM marker aan de voorkant om de LTR basislijn te dwingen voor de terminal emulator.
    spans = []

    visible_cells.each do |cell|
      final_style = cell[:style] ? cell[:style].dup : {}

      if is_handwritten && !is_latin_or_common.call(cell[:char])
        final_style[:modifiers] = Array(final_style[:modifiers]) | [:italic]
      end

      spans << RatatuiRuby::Text::Span.new(
        content: cell[:char],
        style: final_style
      )
    end

    line = RatatuiRuby::Text::Line.new(spans: spans)

    frame.render_widget(
      RatatuiRuby::Widgets::Paragraph.new(text: line, alignment: :left, wrap: false),
      field_inner_area
    )
    nil
  end

  def self.calculate_centered_rect(r, exact_width_x, exact_height_y)
    remaining_height = r.height - exact_height_y
    top_and_bottom_space = [remaining_height / 2, 0].max

    _top, middle_row, _bottom = RatatuiRuby::Layout::Layout.split(
      r,
      direction: :vertical,
      constraints: [
        RatatuiRuby::Layout::Constraint.length(top_and_bottom_space),
        RatatuiRuby::Layout::Constraint.length(exact_height_y),
        RatatuiRuby::Layout::Constraint.length(top_and_bottom_space)
      ]
    )

    remaining_width = r.width - exact_width_x
    left_and_right_space = [remaining_width / 2, 0].max

    _left, centered_popup, _right = RatatuiRuby::Layout::Layout.split(
      middle_row,
      direction: :horizontal,
      constraints: [
        RatatuiRuby::Layout::Constraint.length(left_and_right_space),
        RatatuiRuby::Layout::Constraint.length(exact_width_x),
        RatatuiRuby::Layout::Constraint.length(left_and_right_space)
      ]
    )

    centered_popup
  end

  def self.active_form_input_direction(popup_data)
    return nil unless popup_data&.dig(:type) == :form

    fields = popup_data[:fields] || {}
    focus = popup_data[:form_focus] || fields.keys.first
    field_obj = fields[focus]

    return nil unless field_obj
    return nil unless field_obj.respond_to?(:text)
    return nil unless field_obj.respond_to?(:cursor_index)

    text = field_obj.text.to_s
    return nil if text.empty?

    chars = text.chars
    cursor = [[field_obj.cursor_index.to_i, 0].max, chars.length].min

    rtl_char = lambda do |char|
      char.to_s.match?(/[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]/)
    end

    strong_direction = lambda do |char|
      next nil unless char

      if rtl_char.call(char)
        :rtl
      elsif char.match?(/[[:alpha:]]/)
        :ltr
      end
    end

    # Geef voorrang aan de letter direct op de cursorpositie.
    direction = strong_direction.call(chars[cursor])
    return direction if direction

    # Als de cursor aan het einde staat, of op witruimte/leestekens,
    # zoek dan de dichtstbijzijnde sterke letter.
    left = cursor - 1
    right = cursor + 1

    while left >= 0 || right < chars.length
      if left >= 0
        direction = strong_direction.call(chars[left])
        return direction if direction

        left -= 1
      end

      next unless right < chars.length

      direction = strong_direction.call(chars[right])
      return direction if direction

      right += 1
    end

    nil
  end
end
