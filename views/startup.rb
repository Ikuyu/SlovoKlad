# frozen_string_literal: true

require 'fileutils'

module StartupView
  MAX_LOCAL_FONT_FILE_SIZE = 4 * 1024 * 1024
  private

  MAX_THEME_REFERENCE_FILE_SIZE = 64 * 1024

  def read_theme_reference_colors(path)
    source = File.open(path, 'r:utf-8') do |file|
      return [] if file.stat.size > MAX_THEME_REFERENCE_FILE_SIZE

      content = file.read(MAX_THEME_REFERENCE_FILE_SIZE + 1)
      return [] if content.bytesize > MAX_THEME_REFERENCE_FILE_SIZE

      content
    end

    source.scan(/#[0-9a-fA-F]{6}/)
  rescue SystemCallError, IOError
    []
  end

  def parse_local_flf_font(font_path)
    return nil unless File.file?(font_path)

    source = File.open(font_path, 'r:utf-8') do |file|
      return nil if file.stat.size > MAX_LOCAL_FONT_FILE_SIZE

      content = file.read(MAX_LOCAL_FONT_FILE_SIZE + 1)
      return nil if content.bytesize > MAX_LOCAL_FONT_FILE_SIZE

      content
    end

    lines = source.lines.map do |line|
      line.chomp.encode('UTF-8', invalid: :replace, undef: :replace, replace: '')
    end
    return nil if lines.empty?

    # FIGfont header: signature/hardblank followed by height and comment_lines.
    header = lines.first
    return nil unless header.start_with?('flf2a')

    header_parts = header[6..].to_s.split
    hardblank = header[5] || '$'
    height = begin
      Integer(header_parts[0], 10)
    rescue StandardError
      0
    end
    comment_lines = begin
      Integer(header_parts[4], 10)
    rescue StandardError
      0
    end
    return nil unless height.positive? && comment_lines >= 0

    # Comment_Lines counts the exact number of rows after the header, including blank rows.
    index = 1 + comment_lines
    return nil if index >= lines.length

    font_matrix = {}
    next_ascii_code = 32

    # FIGcharacters can follow each other directly or be preceded
    # by a code-tag line (e.g. 196 or 0x00C4). Consume each glyph individually,
    # not with each_slice(height), which would treat code tags as glyph rows.
    while index < lines.length
      code = nil
      tag = lines[index].match(/\A\s*(0x[0-9a-fA-F]+|\d+)\s+\z/)
      if tag
        token = tag[1]
        code = token.start_with?('0x') ? token.to_i(16) : token.to_i
        index += 1
      else
        code = next_ascii_code
      end

      break if index + height > lines.length

      glyph_start_index = index
      glyph_rows = lines[index, height]
      index += height
      next_ascii_code = code + 1 unless tag

      # The FIGfont endmark appears at the end of each row; the final glyph row
      # conventionally uses two endmarks. Determine the character per glyph.
      endmark = glyph_rows.last.to_s[-1]
      next if endmark.nil?

      debug_glyph = ENV['SLOVOKLAD_DEBUG_FIGFONT_GLYPH'] == '1' &&
                    code.between?(0, 127) && 'SlovoKlad'.include?(code.chr)
      if debug_glyph
        log_path = File.join(Dir.home, 'slovoklad-figfont-debug.log')
        File.open(log_path, 'a:utf-8') do |file|
          file.puts("\n--- Parser glyph U+#{code.to_s(16).upcase} at source line #{glyph_start_index + 1} ---")
          file.puts("tag=#{tag && tag[1].inspect} next_ascii_code=#{next_ascii_code} height=#{height} hardblank=#{hardblank.inspect} endmark=#{endmark.inspect}")
          file.puts("index=#{glyph_start_index} lines_at_index=#{lines[glyph_start_index].inspect}")
          file.puts("source_at_index=#{source.lines[glyph_start_index].inspect}")
          file.puts("glyph_rows_first=#{glyph_rows.first.inspect}")
          glyph_rows.each_with_index { |row, row_index| file.puts("raw#{row_index}=#{row.inspect}") }
        end
      end

      cleaned_rows = glyph_rows.each_with_index.map do |row, row_index|
        # Every FIGcharacter row has one endmark; only the final row has two.
        # Removing up to two from every row can accidentally eat real glyph
        # content when its last visible character matches the endmark.
        cleaned = row.delete_suffix(endmark)
        cleaned = cleaned.delete_suffix(endmark) if row_index == height - 1
        cleaned.gsub(hardblank, ' ')
      end

      if debug_glyph
        File.open(File.join(Dir.home, 'slovoklad-figfont-debug.log'), 'a:utf-8') do |file|
          cleaned_rows.each_with_index { |row, row_index| file.puts("clean#{row_index}=#{row.inspect}") }
        end
      end

      begin
        font_matrix[code.chr(Encoding::UTF_8)] = cleaned_rows if code >= 0
      rescue RangeError, ArgumentError
        # Skip invalid code tags without blocking the entire font.
      end
    end

    return nil if font_matrix.empty?

    { matrix: font_matrix, height: height }
  end

  # Return stable cell positions for each FIGfont character. Rendering each
  # glyph separately avoids Unicode-heavy banners disappearing as rich-text spans.
  def write_figfont_debug_log(font_path, font_data, app_title, region, glyph_layout)
    log_path = File.join(Dir.home, 'slovoklad-figfont-debug.log')
    File.open(log_path, 'a:utf-8') do |file|
      file.puts("\n=== Startup FIGfont debug: #{Time.now.utc} ===")
      file.puts("font=#{File.basename(font_path)} path=#{font_path}")
      file.puts("title=#{app_title.inspect} viewport=#{region.width}x#{region.height} at #{region.x},#{region.y}")
      file.puts("font_height=#{font_data[:height]} glyphs=#{glyph_layout.length}")
      glyph_layout.each do |glyph|
        file.puts("glyph=#{glyph[:char].inspect} codepoint=U+#{glyph[:char].ord.to_s(16).upcase} x=#{glyph[:x]} width=#{glyph[:width]}")
        Array(glyph[:rows]).each_with_index do |row, index|
          visible = row.each_char.map { |char| char.match?(/\A\s\z/) ? ' ' : '#' }.join
          file.puts("  row#{index}=#{row.inspect} bytes=#{row.bytesize} chars=#{row.each_char.count} visible=#{visible.inspect}")
        end
      end
    end
    log_path
  rescue StandardError => error
    warn("SlovoKlad FIGfont debug log failed: #{error.class}: #{error.message}")
    nil
  end

  def build_figfont_glyph_layout(app_title, font_data, start_x, spacing)
    x = start_x
    app_title.each_char.with_index.map do |char, char_idx|
      rows = font_data[:matrix][char]
      width = rows ? rows.map { |row| Unicode::DisplayWidth.of(row) }.max : 4
      glyph = { char: char, rows: rows, x: x, width: width }
      x += width + (char_idx < app_title.length - 1 ? spacing : 0)
      glyph
    end
  end

  # 📊 DE GEZUIVERDE STRIPING EN CENTRERINGS ENGINE
  def build_dynamic_flf_banner(app_title, font_data, spacing)
    matrix = font_data[:matrix]
    height = font_data[:height]

    letter_widths = {}
    app_title.each_char do |char|
      letter_widths[char] = if matrix.key?(char)
                              matrix[char].map { |row| Unicode::DisplayWidth.of(row) }.max
                            else
                              4
                            end
    end

    banner_lines = Array.new(height) { +'' }

    (0...height).each do |line_idx|
      app_title.each_char.with_index do |char, char_idx|
        if matrix.key?(char)
          raw_segment = matrix[char][line_idx].to_s
          raw_width = Unicode::DisplayWidth.of(raw_segment)
          padding = [letter_widths[char] - raw_width, 0].max

          banner_lines[line_idx] << raw_segment
          banner_lines[line_idx] << (' ' * padding)
        else
          banner_lines[line_idx] << (' ' * letter_widths[char])
        end

        banner_lines[line_idx] << (' ' * spacing) if char_idx < app_title.length - 1
      end
    end

    total_width = Unicode::DisplayWidth.of(banner_lines.first.to_s)
    [banner_lines, total_width, height]
  end

  STARTUP_PIXEL_FONT = {
    'A' => %w[0110 1001 1111 1001 1001],
    'D' => %w[1110 1001 1001 1001 1110],
    'K' => %w[1001 1010 1100 1010 1001],
    'L' => %w[1000 1000 1000 1000 1111],
    'O' => %w[0110 1001 1001 1001 0110],
    'S' => %w[0111 1000 0110 0001 1110],
    'V' => %w[1001 1001 1001 0110 0110],
    'А' => %w[0110 1001 1111 1001 1001],
    'В' => %w[1110 1001 1110 1001 1110],
    'Д' => %w[0110 1001 1001 1111 1001],
    'К' => %w[1001 1010 1100 1010 1001],
    'Л' => %w[0011 0101 1001 1001 1001],
    'О' => %w[0110 1001 1001 1001 0110],
    'С' => %w[0111 1000 1000 1000 0111]
  }.freeze

  def font_title_contains_non_ascii_glyphs?(app_title, font_data)
    app_title.each_char.any? do |char|
      font_data[:matrix][char]&.any? { |row| !row.ascii_only? }
    end
  end

  def startup_span(content, fg, bg_color)
    RatatuiRuby::Text::Span.new(content: content, style: { fg: fg, bg: bg_color, modifiers: [:bold] })
  end

  def startup_line_from_segments(segments, bg_color)
    RatatuiRuby::Text::Line.new(spans: segments.map { |content, color| startup_span(content, color, bg_color) })
  end

  # Pick a palette order that maximizes the weakest contrast between neighboring
  # logo/bar colors, while also keeping every chosen color distinct from the background.
  # This uses only colors supplied by the active theme, including user-defined themes.
  def startup_contrast_palette(settings, fallback, bg_color)
    # Preserve the seven original theme-item relationships: each key has one
    # shared replacement color wherever that key is used in the startup screen.
    keys = %i[
      foreground search_results_background selected_row_background
      window_shortcut_section window_title window_border table_header_text
    ]

    theme_name = (settings.theme || :default).to_s.gsub(/\A:/, '').to_sym
    theme_table = AppThemes::THEME_DATA[theme_name] || {}
    terminal_palette = if settings.respond_to?(:theme_items)
                         settings.theme_items.each_with_object({}) do |(key, value), palette|
                           match = key.to_s.match(/\Astartup_palette_ansi_(\d+)\z/)
                           palette[match[1].to_i] = value if match
                         end
                       else
                         {}
                       end

    parse_rgb = lambda do |value|
      match = value.to_s.match(/\A#?([0-9a-fA-F]{6})\z/)
      match && match[1].scan(/../).map { |part| part.to_i(16) / 255.0 }
    end

    # Terminal theme roles may be ANSI indices. Resolve those to the actual
    # colors queried from the running terminal before scoring them.
    source_colors = keys.to_h do |key|
      value = settings.theme_item(key) || fallback[key]
      value = terminal_palette[value] if value.is_a?(Integer) && terminal_palette.key?(value)
      [key, value]
    end

    # Use the supplied iTerm2 palettes as coherent role references for the
    # terminal theme. Keep the live terminal foreground/background, but use
    # the matching dark/light palette for the six decorative startup roles.
    if theme_name == :terminal
      terminal_background = parse_rgb.call(bg_color || fallback[:background])
      background_brightness = if terminal_background
                                terminal_background[0] * 0.2126 +
                                  terminal_background[1] * 0.7152 +
                                  terminal_background[2] * 0.0722
                              else
                                0.0
                              end

      iterm_palette = if background_brightness >= 0.5
                        {
                          window_border: '#5555ff',
                          window_title: '#bb0000',
                          window_shortcut_section: '#000000',
                          table_header_text: '#bb00bb',
                          selected_row_background: '#00bbbb',
                          search_results_background: '#0000bb'
                        }
                      else
                        {
                          window_border: '#5555ff',
                          window_title: '#F0776D',
                          window_shortcut_section: '#ffff55',
                          table_header_text: '#ff55ff',
                          selected_row_background: '#00bbbb',
                          search_results_background: '#55ff55'
                        }
                      end
      iterm_palette.each { |key, value| source_colors[key] = value }
    end

    all_theme_colors = theme_table.reject { |key, _value| key.to_sym == :background }.values
    if settings.respond_to?(:theme_items) && settings.theme_items
      all_theme_colors.concat(
        settings.theme_items.reject { |key, _value| key.to_sym == :background }.values
      )
    end
    all_theme_colors.concat(terminal_palette.values)

    # In Terminal mode, use the bundled theme files as a reference palette
    # when the terminal reports only part of its ANSI palette.
    if theme_name == :terminal
      @startup_theme_reference_palette ||= Dir[
        File.expand_path('../themes/*.theme.rb', __dir__)
      ].flat_map do |path|
        begin
          File.read(path).scan(/#[0-9a-fA-F]{6}/)
        rescue SystemCallError
          []
        end
      end.uniq
      all_theme_colors.concat(@startup_theme_reference_palette)
    end

    candidates = all_theme_colors.compact.uniq.select { |value| parse_rgb.call(value) }
    candidates.concat(source_colors.values.compact.select { |value| parse_rgb.call(value) })
    candidates.uniq!
    candidates = source_colors.values.compact.uniq.select { |value| parse_rgb.call(value) } if candidates.empty?

    background = bg_color || fallback[:background]
    background = candidates.first unless parse_rgb.call(background)

    cache_key = [theme_name, source_colors, candidates, background]
    return @startup_contrast_palette_cache[:mapping] if
      @startup_contrast_palette_cache && @startup_contrast_palette_cache[:key] == cache_key

    if candidates.empty?
      @startup_contrast_palette_cache = { key: cache_key, mapping: source_colors }
      return source_colors
    end

    luminance = lambda do |value|
      channels = parse_rgb.call(value).map do |channel|
        channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055)**2.4
      end
      channels.zip([0.2126, 0.7152, 0.0722]).sum { |channel, weight| channel * weight }
    end

    contrast_ratio = lambda do |left, right|
      light_left = luminance.call(left)
      light_right = luminance.call(right)
      ([light_left, light_right].max + 0.05) / ([light_left, light_right].min + 0.05)
    end

    color_distance = lambda do |left, right|
      a = parse_rgb.call(left)
      b = parse_rgb.call(right)
      Math.sqrt(a.zip(b).sum { |x, y| (x - y)**2 }) / Math.sqrt(3.0)
    end

    contrast_score = lambda do |left, right|
      distance = color_distance.call(left, right)
      ratio = contrast_ratio.call(left, right)
      0.55 * distance + 0.45 * [[(ratio - 1.0) / 6.0, 0.0].max, 1.0].min
    end

    adjacent_pairs = [
      %i[search_results_background window_shortcut_section],
      %i[window_shortcut_section selected_row_background],
      %i[selected_row_background window_title],
      %i[window_title foreground],
      %i[window_border table_header_text],
      %i[table_header_text window_title],
      %i[table_header_text window_shortcut_section],
      %i[window_shortcut_section foreground],
      %i[foreground window_border],
      %i[table_header_text selected_row_background],
      %i[selected_row_background foreground]
    ]

    # Accept either sufficient luminance contrast or clear chromatic
    # separation from the background. The latter keeps distinctive theme
    # colors (e.g. the Default theme's red) without allowing white-on-white.
    readable_candidates = candidates.select do |candidate|
      contrast_ratio.call(candidate, background) >= 3.0 ||
        color_distance.call(candidate, background) >= 0.35
    end
    if readable_candidates.empty?
      best_background_ratio = candidates.map { |candidate| contrast_ratio.call(candidate, background) }.max
      readable_candidates = candidates.select do |candidate|
        contrast_ratio.call(candidate, background) == best_background_ratio
      end
    end

    mapping = {}
    keys.each_with_index do |key, index|
      original = source_colors[key]
      chosen = original if original && readable_candidates.include?(original) && !mapping.value?(original)
      chosen ||= readable_candidates.find { |candidate| !mapping.value?(candidate) }
      chosen ||= readable_candidates[index % readable_candidates.length]
      mapping[key] = chosen
    end

    score_mapping = lambda do |candidate_mapping|
      pair_scores = adjacent_pairs.map do |left, right|
        contrast_score.call(candidate_mapping[left], candidate_mapping[right])
      end
      background_ratios = keys.map do |key|
        contrast_ratio.call(candidate_mapping[key], background)
      end
      original_role_matches = keys.count do |key|
        candidate_mapping[key] == source_colors[key]
      end
      [candidate_mapping.values.uniq.length, original_role_matches,
       (pair_scores.min || 0.0), (background_ratios.min || 0.0), pair_scores.sum]
    end

    best_score = score_mapping.call(mapping)
    loop do
      improved = false
      keys.each do |key|
        local_mapping = mapping
        local_score = best_score
        readable_candidates.each do |candidate|
          next if candidate == mapping[key]

          trial = mapping.merge(key => candidate)
          trial_score = score_mapping.call(trial)
          if (trial_score <=> local_score).positive?
            local_mapping = trial
            local_score = trial_score
          end
        end
        if (local_score <=> best_score).positive?
          mapping = local_mapping
          best_score = local_score
          improved = true
        end
      end
      break unless improved
    end

    @startup_contrast_palette_cache = { key: cache_key, mapping: mapping }
    mapping
  end

  def render_custom_startup_logo(tui, frame, region, bg_color)
    settings = AppConfig.settings
    fallback = AppThemes::THEME_DATA[:default]
    contrast_palette = startup_contrast_palette(settings, fallback, bg_color)
    color = ->(key) { contrast_palette[key] || settings.theme_item(key) || fallback[key] }
    foreground = color.call(:foreground)
    yellow = color.call(:search_results_background)
    purple = color.call(:window_shortcut_section)
    red = color.call(:selected_row_background)
    green = color.call(:window_title)
    width = region.width.to_i
    height = region.height.to_i
    word = CliHandler.options[:russian_title] == true ? 'СЛОВОКЛАД' : 'SLOVOKLAD'
    glyphs = word.chars.map do |char|
      STARTUP_PIXEL_FONT.fetch(char).map do |row|
        row.chars.map { |pixel| pixel * 2 }.join.tr('1', '█').tr('0', ' ')
      end
    end
    logo_width = glyphs.sum { |glyph| glyph.first.length } + glyphs.length - 1
    return false if width < logo_width

    logo_colors = [yellow, yellow, yellow, purple, red, green, foreground, foreground, foreground]
    bar_width = (width * 0.72).round
    bar_width -= bar_width % 2
    bar_width = [bar_width, logo_width].max
    bar_left = (width - bar_width) / 2

    top_colors = {
      outer_left: color.call(:window_border),
      middle_left: color.call(:table_header_text),
      right: foreground
    }
    lower_colors = top_colors.dup
    top_accent = green
    lower_accent = purple

    make_segmented_bar = lambda do |accent_color, colors|
      gap = 2
      usable_cells = (bar_width - (gap * 2)) / 2
      outer_width = (usable_cells * 0.23).round
      middle_width = usable_cells - (outer_width * 2)
      middle_left = (middle_width * 0.17).round
      middle_accent = (middle_width * 0.65).round + 1
      middle_right = middle_width - middle_left - middle_accent

      [
        ["██" * outer_width, colors[:outer_left]],
        [' ' * gap, bg_color],
        ["██" * middle_left, colors[:middle_left]],
        ["██" * middle_accent, accent_color],
        ["██" * middle_right, colors[:right]],
        [' ' * gap, bg_color],
        ["██" * outer_width, colors[:right]]
      ]
    end

    lower_three_colors = [color.call(:table_header_text), red, foreground]
    total_cells = bar_width / 2
    usable_cells = (bar_width - 4) / 2
    outer_width = (usable_cells * 0.23).round
    middle_width = usable_cells - (outer_width * 2)
    middle_segment = (middle_width * 0.65).round + 1
    remaining = total_cells - middle_segment
    first_width = remaining / 2
    third_width = remaining - first_width
    continuous_segments = [
      ["██" * first_width, lower_three_colors[0]],
      ["██" * middle_segment, lower_three_colors[1]],
      ["██" * third_width, lower_three_colors[2]]
    ]
    thin_segments = [
      ["▁▁" * first_width, lower_three_colors[0]],
      ["▁▁" * middle_segment, lower_three_colors[1]],
      ["▁▁" * third_width, lower_three_colors[2]]
    ]

    rows = []
    3.times { rows << make_segmented_bar.call(top_accent, top_colors) }
    rows << nil
    5.times do |row|
      segments = []
      glyphs.each_with_index do |glyph, index|
        segments << [glyph[row], logo_colors[index]]
        segments << [' ', bg_color] unless index == glyphs.length - 1
      end
      rows << segments
    end
    rows << nil
    rows << make_segmented_bar.call(lower_accent, lower_colors)
    rows << thin_segments
    rows << continuous_segments

    # Center the logo, three-row gap, and dismiss prompt as one composition.
    prompt_gap = 3
    composition_height = rows.length + prompt_gap + 1
    return false if height < composition_height

    start_y = region.y + ((height - composition_height) / 2)
    rows.each_with_index do |segments, index|
      next unless segments

      content_width = segments.sum { |text, _| text.length }
      x = if index < 3 || index >= 9
            region.x + bar_left
          else
            region.x + ((width - content_width) / 2)
          end
      line = RatatuiRuby::Text::Line.new(
        spans: segments.map do |text, fg|
          RatatuiRuby::Text::Span.new(content: text, style: { fg: fg, bg: bg_color, modifiers: [:bold] })
        end
      )
      frame.render_widget(
        tui.paragraph(text: line),
        RatatuiRuby::Layout::Rect.new(x, start_y + index, content_width, 1)
      )
    end

    prompt = '— Press any key to continue —'
    prompt_x = region.x + ((width - prompt.length) / 2)
    prompt_style = { fg: color.call(:window_shortcut_section), bg: bg_color, modifiers: [:dim] }
    # Leave three empty rows between the logo and the dismiss prompt.
    prompt_y = start_y + rows.length + prompt_gap
    if prompt_y < region.y + height
      frame.render_widget(
        tui.paragraph(text: prompt, style: prompt_style),
        RatatuiRuby::Layout::Rect.new(prompt_x, prompt_y, prompt.length, 1)
      )
    end
    true
  end

  def render_startup_screen_view(tui, frame, region)
    unless @startup_chime_played
      SoundManager.play(:chime)
      @startup_chime_played = true
    end

    bg_color = AppConfig.settings.theme_item(:background)

    frame.render_widget(RatatuiRuby::Widgets::Clear.new, region) if defined?(RatatuiRuby::Widgets::Clear)
    bg_block = RatatuiRuby::Widgets::Block.new(style: { bg: bg_color }, borders: [:none])
    frame.render_widget(bg_block, region)

    russian_title = CliHandler.options[:russian_title] == true
    app_title = russian_title ? 'СловоКлад' : @app_name.to_s
    reg_width = region.width.to_i
    reg_height = region.height.to_i

    if russian_title || AppConfig.settings.startup_screen_use_custom_logo != false
      return if render_custom_startup_logo(tui, frame, region, bg_color)

      # Keep the size warning visible even when the terminal is too short
      # to display the full multi-line startup fallback.
      size_warning = '[Window too small for pixel logo]'
      fallback_lines = if reg_height >= 5
                         [app_title, '', size_warning, '', '— Press any key to continue —']
                       else
                         [size_warning]
                       end
      text_style = { fg: AppConfig.settings.theme_item(:table_header_text), bg: bg_color,
                     modifiers: [:bold] }
      prompt_style = { fg: AppConfig.settings.theme_item(:window_shortcut_section), bg: bg_color,
                       modifiers: %i[dim] }
      start_y = region.y + [((reg_height - fallback_lines.length) / 2).floor, 0].max
      fallback_lines.each_with_index do |line_content, idx|
        line_w = line_content.length
        centered_x = region.x + [((reg_width - line_w) / 2).floor, 0].max
        next unless (start_y + idx) < (region.y + reg_height)

        frame.render_widget(
          tui.paragraph(text: line_content, style: idx.zero? ? text_style : prompt_style),
          RatatuiRuby::Layout::Rect.new(centered_x, start_y + idx, [line_w, reg_width].min, 1)
        )
      end
      return
    end

    configured_font = AppConfig.settings.startup_screen_font_name || 'colossal.flf'
    font_path = File.expand_path(
      File.join('..', 'fonts', File.basename(configured_font)),
      __dir__
    )
    font_data = parse_local_flf_font(font_path)

    # Use a FIGfont for the Russian title when it contains every required
    # Cyrillic glyph; otherwise keep the readable plain-text fallback.
    if russian_title && (font_data.nil? || app_title.each_char.any? { |char| !font_data[:matrix].key?(char) })
      title_style = { fg: AppConfig.settings.theme_item(:table_header_text), bg: bg_color,
                      modifiers: [:bold] }
      prompt_style = { fg: AppConfig.settings.theme_item(:window_shortcut_section), bg: bg_color,
                       modifiers: %i[dim] }
      lines = [app_title, '', '— Press any key to continue —']
      start_y = region.y + [((reg_height - lines.length) / 2).floor, 0].max
      lines.each_with_index do |line_content, idx|
        line_width = line_content.length
        centered_x = region.x + [((reg_width - line_width) / 2).floor, 0].max
        next unless (start_y + idx) < (region.y + reg_height)

        frame.render_widget(
          tui.paragraph(text: line_content, style: idx.zero? ? title_style : prompt_style),
          RatatuiRuby::Layout::Rect.new(centered_x, start_y + idx, [line_width, reg_width].min, 1)
        )
      end
      return
    end

    # Use the same contrast-safe theme palette as the custom startup logo so
    # FIGfont glyphs remain visible against the active background.
    contrast_palette = startup_contrast_palette(
      AppConfig.settings, AppThemes::THEME_DATA[:default], bg_color
    )
    text_style = { fg: contrast_palette[:table_header_text], bg: bg_color, modifiers: [:bold] }
    prompt_style = { fg: AppConfig.settings.theme_item(:window_shortcut_section), bg: bg_color,
                     modifiers: %i[dim] }

    # Safe status fallback when the .flf file is not yet present on disk.
    # FALLBACK 1: If the .flf file is missing from disk.
    if font_data.nil?
      fallback_lines = [
        "#{app_title}",
        '', # Lege regel voor ademruimte
        "[Font missing at: #{File.basename(font_path)}]",
        '', # Lege regel voor ademruimte
        '— Press any key to continue —'
      ]

      start_y = region.y + [((reg_height - fallback_lines.length) / 2).floor, 0].max
      fallback_lines.each_with_index do |line_content, idx|
        line_w = line_content.length
        centered_x = region.x + [((reg_width - line_w) / 2).floor, 0].max

        # 🔐 SAFETY GUARD: Draw only within the physical window bounds.
        next unless (start_y + idx) < (region.y + reg_height)

        frame.render_widget(
          tui.paragraph(text: line_content, style: idx.zero? ? text_style : prompt_style),
          RatatuiRuby::Layout::Rect.new(centered_x, start_y + idx, [line_w, reg_width].min, 1)
        )
      end
      return
    end

    # Do not silently render missing FIGfont glyphs as blank spaces. This also
    # identifies the selected font when diagnosing startup-screen rendering.
    missing_glyphs = app_title.each_char.reject { |char| font_data[:matrix].key?(char) }
    unless missing_glyphs.empty?
      font_label = "Font: #{File.basename(configured_font, '.flf')}"
      missing_label = "[Font missing glyphs: #{File.basename(font_path)}]"
      fallback_lines = if reg_height >= 5
                         [app_title, '', missing_label, font_label, '— Press any key to continue —']
                       else
                         [missing_label]
                       end
      start_y = region.y + [((reg_height - fallback_lines.length) / 2).floor, 0].max
      fallback_lines.each_with_index do |line_content, idx|
        line_w = line_content.length
        centered_x = region.x + [((reg_width - line_w) / 2).floor, 0].max
        next unless (start_y + idx) < (region.y + reg_height)

        frame.render_widget(
          tui.paragraph(text: line_content, style: idx.zero? ? text_style : prompt_style),
          RatatuiRuby::Layout::Rect.new(centered_x, start_y + idx, [line_w, reg_width].min, 1)
        )
      end
      return
    end

    # CONFIGURATION ARGUMENT: Change the third argument (currently '1') to add extra spacing between letters.
    final_ascii_lines, total_ascii_width, font_height = build_dynamic_flf_banner(app_title, font_data, 1)

    trailing_empty_rows = 0
    final_ascii_lines.reverse_each do |line|
      break unless line.strip.empty?

      trailing_empty_rows += 1
    end

    effective_visual_height = font_height - trailing_empty_rows
    effective_visual_height = 1 if effective_visual_height <= 0

    # VEILIGHEIDS-POORTWACHTER VOOR RESIZING:
    if reg_height < (effective_visual_height + 8) || reg_width < (total_ascii_width + 6)
      size_warning = "[Window too small for font: #{File.basename(font_path)}]"
      fallback_lines = if reg_height >= 5
                         [app_title, '', size_warning, '', '— Press any key to continue —']
                       else
                         [size_warning]
                       end

      start_y = region.y + [((reg_height - fallback_lines.length) / 2).floor, 0].max
      fallback_lines.each_with_index do |line_content, idx|
        line_w = line_content.length
        centered_x = region.x + [((reg_width - line_w) / 2).floor, 0].max

        # 🔐 SAFETY GUARD: Draw only within the physical window bounds.
        next unless (start_y + idx) < (region.y + reg_height)

        frame.render_widget(
          tui.paragraph(text: line_content, style: idx.zero? ? text_style : prompt_style),
          RatatuiRuby::Layout::Rect.new(centered_x, start_y + idx, [line_w, reg_width].min, 1)
        )
      end
      return
    end

    start_y = region.y + ((reg_height - (effective_visual_height + 3)) / 2).floor
    prompt_style = { fg: AppConfig.settings.theme_item(:window_shortcut_section), bg: bg_color,
                     modifiers: %i[dim] }

    # Keep the original banner geometry, but apply the logo palette per glyph.
    # FIGfont rows can contain multi-column Unicode characters, so use terminal
    # display width (not String#length) for both glyph sizing and padding.
    contrast_palette = startup_contrast_palette(
      AppConfig.settings, AppThemes::THEME_DATA[:default], bg_color
    )
    font_colors = [
      contrast_palette[:search_results_background],
      contrast_palette[:search_results_background],
      contrast_palette[:search_results_background],
      contrast_palette[:window_shortcut_section],
      contrast_palette[:selected_row_background],
      contrast_palette[:window_title],
      contrast_palette[:foreground],
      contrast_palette[:foreground],
      contrast_palette[:foreground]
    ]
    # Render each FIGfont glyph in its own terminal cell region. Combining all
    # glyphs into one rich-text line can cause Unicode-heavy FIGfonts to vanish
    # in RatatuiRuby, even when their parsed rows and measured widths are valid.
    centered_x = region.x + ((reg_width - total_ascii_width) / 2).floor
    glyph_layout = build_figfont_glyph_layout(app_title, font_data, centered_x, 1)

    # Diagnostic override: draw each character in the terminal's regular text
    # font at the exact FIGfont glyph origin. This separates layout/viewport
    # problems from FIGfont glyph rendering problems.
    position_probe = ENV['SLOVOKLAD_DEBUG_FIGFONT_POSITIONS'] == '1' &&
                     %w[calvin_s maxiwi miniwi terminus terminus_dots tubes 3d].include?(
                       File.basename(configured_font, '.flf')
                     )

    glyph_probe = ENV['SLOVOKLAD_DEBUG_FIGFONT_GLYPH'] == '1' &&
                   %w[calvin_s maxiwi miniwi terminus terminus_dots tubes 3d].include?(
                     File.basename(configured_font, '.flf')
                   )

    if glyph_probe
      write_figfont_debug_log(font_path, font_data, app_title, region, glyph_layout)
    elsif position_probe
      glyph_layout.each_with_index do |glyph, char_idx|
        style = {
          fg: font_colors[[char_idx, font_colors.length - 1].min],
          bg: bg_color,
          modifiers: [:bold]
        }
        frame.render_widget(
          tui.paragraph(text: glyph[:char].to_s, style: style),
          RatatuiRuby::Layout::Rect.new(glyph[:x], start_y, [glyph[:width], 1].max, 1)
        )
      end
    else
      effective_visual_height.times do |line_idx|
        glyph_layout.each_with_index do |glyph, char_idx|
          glyph_line = glyph[:rows] ? glyph[:rows][line_idx].to_s : ''
          next if glyph_line.empty?

          style = {
            fg: font_colors[[char_idx, font_colors.length - 1].min],
            bg: bg_color,
            modifiers: [:bold]
          }
          frame.render_widget(
            tui.paragraph(text: glyph_line, style: style),
            RatatuiRuby::Layout::Rect.new(glyph[:x], start_y + line_idx, glyph[:width], 1)
          )
        end
      end
    end

    # Font notice at + 1.
    clean_font_display = "Font: #{File.basename(configured_font, '.flf')}"
    font_msg_w = clean_font_display.length
    font_msg_x = region.x + ((reg_width - font_msg_w) / 2).floor

    # Show the selected FIGfont so each F/Shift+F change can be identified
    # while reproducing startup-screen rendering issues.
    frame.render_widget(
      tui.paragraph(text: clean_font_display, style: prompt_style),
      RatatuiRuby::Layout::Rect.new(font_msg_x, start_y + effective_visual_height + 1, font_msg_w, 1)
    )

    # Leave two empty rows between the font banner and the dismiss prompt.
    prompt_msg = '— Press any key to continue —'
    prompt_w = prompt_msg.length
    prompt_x = region.x + ((reg_width - prompt_w) / 2).floor

    frame.render_widget(
      tui.paragraph(text: prompt_msg, style: prompt_style),
      RatatuiRuby::Layout::Rect.new(prompt_x, start_y + effective_visual_height + 3, prompt_w, 1)
    )
  end
end
