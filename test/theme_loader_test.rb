# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'tmpdir'
require_relative '../config/theme_loader'
require_relative '../views/startup'

class ThemeLoaderTest < Minitest::Test
  include StartupView

  def test_skips_oversized_theme_reference_files
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'oversized.theme.rb')
      File.open(path, 'wb') { |file| file.truncate(StartupView::MAX_THEME_REFERENCE_FILE_SIZE + 1) }

      assert_empty send(:read_theme_reference_colors, path)
    end
  end

  def test_extracts_colors_from_a_small_theme_reference_file
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'small.theme.rb')
      File.write(path, "{ background: '#112233', foreground: '#AABBCC' }")

      assert_equal ['#112233', '#AABBCC'], send(:read_theme_reference_colors, path)
    end
  end
  def test_parses_a_literal_theme_hash
    theme = ThemeLoader.parse(<<~THEME)
      {
        name: 'Dracula',
        background: '#282A36',
        foreground: '#F8F8F2',
      }
    THEME

    assert_equal({ 'name' => 'Dracula', 'background' => '#282A36', 'foreground' => '#F8F8F2' },
                 theme.transform_keys(&:to_s))
  end

  def test_accepts_all_bundled_themes
    theme_files = Dir[File.expand_path('../themes/*.theme.rb', __dir__)]
    refute_empty theme_files
    theme_files.each { |path| assert ThemeLoader.load_file(path).any? }
  end

  def test_rejects_executable_ruby_without_running_it
    Dir.mktmpdir do |directory|
      marker = File.join(directory, 'executed')
      source = <<~THEME
        {
          name: 'Unsafe',
          background: '#112233',
        }.tap { File.write(#{marker.inspect}, 'executed') }
      THEME

      assert_raises(ArgumentError) { ThemeLoader.parse(source) }
      refute File.exist?(marker)
    end
  end

  def test_rejects_interpolated_strings
    source = <<~'THEME'
      {
        name: 'Unsafe',
        background: "#{system('touch /tmp/theme-loader-marker')}",
      }
    THEME

    assert_raises(ArgumentError) { ThemeLoader.parse(source) }
  end

  def test_rejects_non_hex_color_values
    source = "{ name: 'Bad', background: 'red' }"

    assert_raises(ArgumentError) { ThemeLoader.parse(source) }
  end

  def test_rejects_duplicate_keys
    source = "{ name: 'Duplicate', background: '#112233', background: '#445566' }"

    assert_raises(ArgumentError) { ThemeLoader.parse(source) }
  end

  def test_rejects_file_that_grows_after_initial_size_check
    fake_file = Object.new
    fake_file.define_singleton_method(:stat) { Struct.new(:size).new(1) }
    requested_read_size = nil
    fake_file.define_singleton_method(:read) do |limit|
      requested_read_size = limit
      ' ' * limit
    end

    File.stub(:open, ->(_path, _mode, &block) { block.call(fake_file) }) do
      assert_raises(ArgumentError) { ThemeLoader.load_file('growing.theme.rb') }
    end

    assert_equal ThemeLoader::MAX_FILE_SIZE + 1, requested_read_size
  end

  def test_rejects_files_larger_than_the_limit
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'large.theme.rb')
      File.write(path, ' ' * (ThemeLoader::MAX_FILE_SIZE + 1))

      assert_raises(ArgumentError) { ThemeLoader.load_file(path) }
    end
  end
end
