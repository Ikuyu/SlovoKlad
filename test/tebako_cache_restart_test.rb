require 'fileutils'
require 'minitest/autorun'
require 'tmpdir'
require_relative '../controllers/concerns/update_handler'

class TebakoCacheRestartTest < Minitest::Test
  def setup
    @previous_tebako_home = ENV.delete('TEBAKO_HOME')
  end

  def teardown
    ENV['TEBAKO_HOME'] = @previous_tebako_home if @previous_tebako_home
  end

  def test_clears_default_user_tebako_cache
    Dir.mktmpdir do |home|
      cache = File.join(home, '.tebako')
      FileUtils.mkdir_p(File.join(cache, 'runtimes'))
      File.write(File.join(cache, 'runtimes', 'cached-runtime'), 'old')
      unrelated = File.join(home, 'slovoklad-data.json')
      File.write(unrelated, '{}')

      Dir.stub(:home, home) do
        SlovoKladRuntimeLog.stub(:write, true) do
          Object.new.extend(UpdateHandler).send(:clear_tebako_cache_before_restart!)
        end
      end

      refute File.exist?(cache)
      assert_equal '{}', File.read(unrelated)
    end
  end

  def test_honors_tebako_home_override_without_touching_default_cache
    Dir.mktmpdir do |home|
      custom_cache = File.join(home, 'custom-tebako-home')
      default_cache = File.join(home, '.tebako')
      FileUtils.mkdir_p(custom_cache)
      FileUtils.mkdir_p(default_cache)
      File.write(File.join(custom_cache, 'cached-runtime'), 'old')
      File.write(File.join(default_cache, 'keep'), 'keep')
      ENV['TEBAKO_HOME'] = custom_cache

      Dir.stub(:home, home) do
        SlovoKladRuntimeLog.stub(:write, true) do
          Object.new.extend(UpdateHandler).send(:clear_tebako_cache_before_restart!)
        end
      end

      refute File.exist?(custom_cache)
      assert_equal 'keep', File.read(File.join(default_cache, 'keep'))
    end
  end
end
