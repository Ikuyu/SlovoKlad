#!/usr/bin/env ruby
# frozen_string_literal: true

# Smoke test for the persistent native renderer and Ruby/Fiddle adapter.
#
# Usage:
#   ruby harfbuzz_freetype_renderer_test.rb FONT_FILE
#   ruby harfbuzz_freetype_renderer_test.rb FONT_FILE "Arabic text?"
#
# Requires a C compiler, pkg-config, HarfBuzz, FreeType, and the Ruby/Fiddle
# standard library. The adapter builds a temporary shared library by default.

require_relative 'lib/harfbuzz_freetype_renderer'

font_path = ARGV[0]
text = ARGV[1] || 'السَّلَامُ عَلَيْكُمْ، كَيْفَ حَالُكُمْ؟'

unless font_path
  warn "Usage: ruby #{$PROGRAM_NAME} FONT_FILE [TEXT]"
  exit 2
end

def bitmap_difference(reference, candidate)
  unless reference.width == candidate.width && reference.height == candidate.height
    return { dimensions_match: false }
  end

  reference_bytes = reference.pixels.bytes
  candidate_bytes = candidate.pixels.bytes
  changed_pixels = 0
  absolute_difference = 0

  reference_bytes.each_slice(4).with_index do |pixel, index|
    offset = index * 4
    other = candidate_bytes.slice(offset, 4)
    changed_pixels += 1 if pixel != other
    pixel.zip(other).each { |left, right| absolute_difference += (left - right).abs }
  end

  total_pixels = reference.width * reference.height
  total_channels = total_pixels * 4
  {
    dimensions_match: true,
    changed_pixels: changed_pixels,
    changed_percent: (changed_pixels * 100.0 / total_pixels),
    mean_channel_difference: (absolute_difference.to_f / total_channels)
  }
end

renderer = nil

begin
  renderer = HarfBuzzFreeTypeRenderer.new(font_path: font_path, pixel_size: 48)
  samples = [text, 'مَرْحَبًا بِكَ؟']
  baselines = {}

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

      invalid_cluster = result.glyphs.find { |glyph| glyph.cluster >= sample.bytesize }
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

      if hinting == :normal
        baselines[index] = result
      else
        difference = bitmap_difference(baselines.fetch(index), result)
        if difference[:dimensions_match]
          puts [
            "bitmap_vs_normal=#{hinting}",
            "render=#{index + 1}",
            "changed_pixels=#{difference[:changed_pixels]}",
            format('changed_percent=%.2f', difference[:changed_percent]),
            format('mean_channel_difference=%.4f', difference[:mean_channel_difference])
          ].join(' ')
        else
          puts "bitmap_vs_normal=#{hinting} render=#{index + 1} dimensions_match=false"
        end
      end
    end
  end

  puts 'PASS: one native renderer completed six Arabic renders and bitmap comparisons.'
rescue StandardError => e
  warn "#{e.class}: #{e.message}"
  exit 1
ensure
  renderer&.close
end
