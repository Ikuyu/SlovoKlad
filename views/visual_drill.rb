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
    graphics_available = @visual_drill_image_source.graphics_supported?
    image = query.empty? || !graphics_available ? nil : @visual_drill_image_source.image_for(card.term, meaning: card.meaning)
    status = query.empty? || !graphics_available ? :missing : @visual_drill_image_source.status_for([card.term, card.meaning].reject { |value| value.to_s.strip.empty? }.join(' | '))

    if image && graphics_available
      @terminal_image_request = @visual_drill_image_source.terminal_request(image, image_rect)
    else
      @terminal_image_request = nil
      @visual_drill_image_source.render_placeholder(frame, tui, image_rect, status)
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
      context_geometry = {
        text_start_x: region.x + 1,
        padding_side: 1,
        middle_sep_x: region.x + (region.width / 2)
      }
      render_drill_context_panel(
        tui, frame, settings, region, context_geometry,
        bg, { fg: dim, bg: bg }, false
      )
    end
  end
end
