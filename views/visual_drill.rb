# frozen_string_literal: true

require_relative '../lib/visual_drill_image_source'

class RatatuiRubyApp
  private

  def render_visual_drill_view(tui, frame, region)
    settings = AppConfig.settings
    @cards_to_test ||= []
    @test_current_idx ||= 0
    @test_show_meaning = false if @test_show_meaning.nil?
    card = @cards_to_test[@test_current_idx]
    bg = settings.theme_item(:background)
    fg = settings.theme_item(:foreground)
    dim = settings.theme_item(:window_border)

    frame.render_widget(tui.paragraph(text: ' ', style: { bg: bg }), region)
    unless card
      frame.render_widget(
        tui.paragraph(text: settings.language_string(:study_visual_drill_empty), alignment: :center,
                      style: { fg: fg, bg: bg }),
        region
      )
      @terminal_image_request = nil
      @visual_drill_previous_hitbox = nil
      @visual_drill_next_hitbox = nil
      return
    end

    line_y = region.y + region.height - (@test_show_context ? 4 : 2)
    image_height = [line_y - (region.y + 1), 1].max
    image_rect = RatatuiRuby::Layout::Rect.new(region.x + 2, region.y + 1,
                                                [region.width - 4, 1].max, image_height)
    query = if card.term.to_s.strip.empty? || card.meaning.to_s.strip.empty?
              ''
            else
              [card.term, card.meaning].map { |value| value.to_s.strip }.join(' ')
            end
    @visual_drill_image_source ||= VisualDrillImageSource.new
    @terminal_image_renderer = @visual_drill_image_source
    image = query.empty? ? nil : @visual_drill_image_source.image_for(query)
    status = query.empty? ? :missing : @visual_drill_image_source.status_for(query)

    if image && @visual_drill_image_source.graphics_supported?
      @terminal_image_request = @visual_drill_image_source.terminal_request(image, image_rect)
    else
      @terminal_image_request = nil
      placeholder = status
      placeholder = :missing unless @visual_drill_image_source.graphics_supported?
      @visual_drill_image_source.render_placeholder(frame, tui, image_rect, placeholder)
    end

    shown_text = @test_show_meaning ? card.meaning.to_s : card.term.to_s
    line = "‹ #{shown_text} ›"
    line_width = [region.width, 1].max
    frame.render_widget(
      tui.paragraph(text: line, alignment: :center, wrap: false,
                    style: { fg: fg, bg: bg }),
      RatatuiRuby::Layout::Rect.new(region.x, line_y, line_width, 1)
    )

    right_start = Unicode::DisplayWidth.of("‹ #{shown_text} ›") - 1
    center_x = region.x + [((region.width - Unicode::DisplayWidth.of(line)) / 2), 0].max
    @visual_drill_previous_hitbox = { x: center_x, y: line_y, width: 1, height: 1 }
    @visual_drill_next_hitbox = { x: center_x + right_start, y: line_y, width: 1, height: 1 }

    if @test_show_context
      divider_y = region.y + region.height - 2
      frame.render_widget(
        tui.paragraph(text: '─' * region.width, style: { fg: dim, bg: bg }),
        RatatuiRuby::Layout::Rect.new(region.x, divider_y, region.width, 1)
      )
      context = card.context.to_s.strip
      context = settings.language_string(:study_context_not_available) if context.empty?
      context_line = "#{settings.language_string(:study_context)}#{context}"
      frame.render_widget(
        tui.paragraph(text: context_line, wrap: false,
                      style: { fg: settings.theme_item(:studysessions_context), bg: bg }),
        RatatuiRuby::Layout::Rect.new(region.x + 1, divider_y + 1, [region.width - 2, 1].max, 1)
      )
    end
  end
end
