#!/usr/bin/env ruby
# frozen_string_literal: true

# Smoke test for the persistent native renderer and Ruby/Fiddle adapter.
#
# Usage:
#   ruby harfbuzz_freetype_renderer_test.rb FONT_FILE
#   ruby harfbuzz_freetype_renderer_test.rb FONT_FILE "Arabic text?"
#
# Requires a C compiler, pkg-config, HarfBuzz, FreeType, and the Ruby Fiddle
# standard library. The adapter builds a temporary shared library by default.

require_relative 'lib/harfbuzz_freetype_renderer'

font_path = ARGV[0]
text = ARGV[1] || 'السَّلَامُ عَلَيْكُمْ، كَيْفَ حَالُكُمْ؟'

unless font_path
  warn "Usage: ruby #{$PROGRAM_NAME} FONT_FILE [TEXT]"
  exit 2
end

renderer = nil

begin
  renderer = HarfBuzzFreeTypeRenderer.new(font_path: font_path, pixel_size: 48)

  samples = [
    text,
    'مَرْحَبًا بِكَ؟'
  ]

  %i[normal light none].each do |hinting|
    samples.each_with_index do |sample, index|
      result = renderer.render(
        sample,
        script: 'Arab',
        direction: 'rtl',
        language: 'ar',
        hinting: hinting,
        foreground: 'C8D6E8'
      )

      unless result.width.positive? && result.height.positive? &&
             result.pixels.bytesize == result.width * result.height * 4 &&
             !result.glyphs.empty?
        raise HarfBuzzFreeTypeRenderer::Error, "Render #{index + 1} (#{hinting}) returned incomplete data"
      end

      invalid_cluster = result.glyphs.find do |glyph|
        glyph.cluster >= sample.bytesize
      end
      if invalid_cluster
        raise HarfBuzzFreeTypeRenderer::Error,
              "Render #{index + 1} (#{hinting}) returned a cluster outside the UTF-8 input"
      end

      visible = result.pixels.bytes.each_slice(4).any? { |pixel| pixel[3].positive? }
      raise HarfBuzzFreeTypeRenderer::Error, "Render #{index + 1} (#{hinting}) is fully transparent" unless visible

      puts [
        "hinting=#{hinting}",
        "render=#{index + 1}",
        "size=#{result.width}x#{result.height}",
        "glyphs=#{result.glyphs.length}",
        "clusters=#{result.glyphs.map(&:cluster).uniq.length}",
        "rgba_bytes=#{result.pixels.bytesize}"
      ].join(' ')
    end
  end

  puts 'PASS: one native renderer completed six Arabic renders across all hinting modes.'
rescue StandardError => e
  warn "#{e.class}: #{e.message}"
  exit 1
ensure
  renderer&.close
end
