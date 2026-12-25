# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'

require_relative '../views/startup'

class StartupFontSafetyTest < Minitest::Test
  include StartupView

  def test_parses_a_bundled_font
    path = File.expand_path('../fonts/tubes.flf', __dir__)

    result = send(:parse_local_flf_font, path)

    refute_nil result
    assert result[:height].positive?
    refute_empty result[:matrix]
  end

  def test_unicode_glyph_fonts_use_legacy_whole_line_rendering
    %w[calvin_s maxiwi miniwi terminus terminus_dots tubes 3d].each do |font_name|
      path = File.expand_path("../fonts/#{font_name}.flf", __dir__)
      font_data = send(:parse_local_flf_font, path)

      refute_nil font_data, "#{font_name} should parse"
      assert send(:font_title_contains_non_ascii_glyphs?, 'SlovoKlad', font_data),
             "#{font_name} should use legacy whole-line rendering"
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
