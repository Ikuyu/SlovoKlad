# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'ratatui_ruby/test_helper'

require_relative '../views/startup'

class StartupFontSafetyTest < Minitest::Test
  include StartupView
  include RatatuiRuby::TestHelper

  def test_parses_a_bundled_font
    path = File.expand_path('../fonts/tubes.flf', __dir__)

    result = send(:parse_local_flf_font, path)

    refute_nil result
    assert result[:height].positive?
    refute_empty result[:matrix]
  end

  def test_unicode_glyph_fonts_retain_non_ascii_glyphs
    %w[calvin_s maxiwi miniwi terminus terminus_dots tubes 3d].each do |font_name|
      path = File.expand_path("../fonts/#{font_name}.flf", __dir__)
      font_data = send(:parse_local_flf_font, path)

      refute_nil font_data, "#{font_name} should parse"
      assert send(:font_title_contains_non_ascii_glyphs?, 'SlovoKlad', font_data),
             "#{font_name} should contain non-ASCII glyph data"
    end
  end

  def test_problem_figfonts_keep_visible_title_glyph_content
    %w[calvin_s maxiwi miniwi terminus terminus_dots tubes 3d].each do |font_name|
      path = File.expand_path("../fonts/#{font_name}.flf", __dir__)
      font_data = send(:parse_local_flf_font, path)

      refute_nil font_data, "#{font_name} should parse"
      'SlovoKlad'.each_char do |character|
        glyph = font_data[:matrix][character]
        refute_nil glyph, "#{font_name} should contain #{character}"
        assert glyph.any? { |row| !row.strip.empty? },
               "#{font_name} should retain visible content for #{character}"
      end
    end
  end

  def test_unicode_figfont_banners_use_terminal_display_width
    %w[calvin_s maxiwi miniwi terminus terminus_dots tubes 3d].each do |font_name|
      path = File.expand_path("../fonts/#{font_name}.flf", __dir__)
      font_data = send(:parse_local_flf_font, path)
      lines, total_width, = send(:build_dynamic_flf_banner, 'SlovoKlad', font_data, 1)

      refute lines.all?(&:empty?), "#{font_name} should produce visible banner rows"
      assert_equal Unicode::DisplayWidth.of(lines.first), total_width,
                   "#{font_name} should report terminal cell width"
      lines.each do |line|
        assert_equal total_width, Unicode::DisplayWidth.of(line),
                     "#{font_name} banner rows should have consistent display width"
      end
    end
  end

  def test_problem_figfonts_have_non_overlapping_glyph_render_positions
    %w[calvin_s maxiwi miniwi terminus terminus_dots tubes 3d].each do |font_name|
      path = File.expand_path("../fonts/#{font_name}.flf", __dir__)
      font_data = send(:parse_local_flf_font, path)
      layout = send(:build_figfont_glyph_layout, 'SlovoKlad', font_data, 10, 1)
      _lines, total_width, = send(:build_dynamic_flf_banner, 'SlovoKlad', font_data, 1)

      assert_equal total_width, layout.last[:x] + layout.last[:width] - 10,
                   "#{font_name} glyph layout should match the banner's measured width"
      assert_equal 'SlovoKlad'.length, layout.length, "#{font_name} should lay out every title glyph"
      layout.each_with_index do |glyph, index|
        assert_operator glyph[:width], :>, 0, "#{font_name} glyph #{glyph[:char]} should have a positive width"
        assert glyph[:rows].any? { |row| !row.strip.empty? },
               "#{font_name} glyph #{glyph[:char]} should retain visible rows"
        next if index == layout.length - 1

        next_glyph = layout[index + 1]
        assert_equal glyph[:x] + glyph[:width] + 1, next_glyph[:x],
                     "#{font_name} glyph positions should not overlap"
      end
    end
  end

  def test_problem_figfonts_render_visible_glyphs_to_a_terminal_buffer
    %w[calvin_s maxiwi miniwi terminus terminus_dots tubes 3d].each do |font_name|
      path = File.expand_path("../fonts/#{font_name}.flf", __dir__)
      font_data = send(:parse_local_flf_font, path)
      _lines, total_width, font_height = send(:build_dynamic_flf_banner, 'SlovoKlad', font_data, 1)
      layout = send(:build_figfont_glyph_layout, 'SlovoKlad', font_data, (122 - total_width) / 2, 1)
      visual_height = font_height
      start_y = (30 - (visual_height + 3)) / 2

      with_test_terminal(122, 30) do
        tui = RatatuiRuby::TUI.new
        RatatuiRuby.draw do |frame|
          visual_height.times do |line_idx|
            layout.each do |glyph|
              glyph_line = glyph[:rows] ? glyph[:rows][line_idx].to_s : ''
              next if glyph_line.empty?

              frame.render_widget(
                tui.paragraph(text: glyph_line),
                RatatuiRuby::Layout::Rect.new(glyph[:x], start_y + line_idx, glyph[:width], 1)
              )
            end
          end
        end

        rendered_rows = buffer_content.drop(start_y).take(visual_height)
        assert rendered_rows.any? { |row| !row.strip.empty? },
               "#{font_name} should render visible FIGfont pixels into the terminal buffer"
      end
    end
  end

  def test_russian_startup_logo_has_all_required_pixel_glyphs
    'СЛОВОКЛАД'.each_char do |character|
      glyph = StartupView::STARTUP_PIXEL_FONT.fetch(character)

      assert_equal 5, glyph.length
      assert glyph.all? { |row| row.match?(/\A[01]{4}\z/) }
    end
  end

  def test_rejects_a_font_larger_than_the_limit
    Dir.mktmpdir('slovoklad-font-test-') do |directory|
      path = File.join(directory, 'oversized.flf')
      File.open(path, 'wb') { |file| file.truncate(StartupView::MAX_LOCAL_FONT_FILE_SIZE + 1) }

      assert_nil send(:parse_local_flf_font, path)
    end
  end
end
