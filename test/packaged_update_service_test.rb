require 'minitest/autorun'
require_relative '../models/packaged_update_service'

class PackagedUpdateServiceTest < Minitest::Test
  def test_defaults_to_the_one_com_update_manifest_url
    previous = ENV.delete('SLOVOKLAD_UPDATE_MANIFEST_URL')
    service = PackagedUpdateService.new

    assert_equal 'https://tope.nu/updates.slovoklad/update-manifest.json',
                 service.send(:manifest_url)
  ensure
    ENV['SLOVOKLAD_UPDATE_MANIFEST_URL'] = previous if previous
  end

  def test_maps_supported_platforms
    assert_equal 'linux-x86_64', PackagedUpdateService.platform_key('x86_64-linux')
    assert_equal 'linux-aarch64', PackagedUpdateService.platform_key('aarch64-linux')
    assert_equal 'macos-arm64', PackagedUpdateService.platform_key('arm64-darwin')
    assert_equal 'macos-x86_64', PackagedUpdateService.platform_key('x86_64-darwin')
    assert_equal 'windows-x86_64', PackagedUpdateService.platform_key('x64-mingw-ucrt')
  end

  def test_rejects_unsupported_platforms
    assert_raises(RuntimeError) { PackagedUpdateService.platform_key('wasm32-wasi') }
  end

  def test_uses_original_argv0_to_locate_the_macos_launcher
    service = PackagedUpdateService.new

    Dir.mktmpdir do |directory|
      launcher = File.join(directory, 'expected-update')
      File.write(launcher, 'launcher')

      Process.stub(:argv0, launcher) do
        assert_equal launcher, service.send(:macos_executable_path)
      end
    end
  end

  def test_fails_closed_when_original_macos_launcher_path_is_missing
    service = PackagedUpdateService.new

    Dir.mktmpdir do |directory|
      missing_launcher = File.join(directory, 'missing-update')

      Process.stub(:argv0, missing_launcher) do
        error = assert_raises(RuntimeError) do
          service.send(:macos_executable_path)
        end
        assert_includes error.message, 'original SlovoKlad executable'
      end
    end
  end

  def test_accepts_https_assets_with_sha256
    service = PackagedUpdateService.new
    assert service.send(:validate_asset!, {
      'url' => 'https://downloads.example.invalid/slovoklad',
      'sha256' => 'a' * 64
    })
  end

  def test_rejects_http_assets
    service = PackagedUpdateService.new
    error = assert_raises(RuntimeError) do
      service.send(:validate_asset!, {
        'url' => 'http://downloads.example.invalid/slovoklad',
        'sha256' => 'a' * 64
      })
    end
    assert_includes error.message, 'HTTPS'
  end


  def test_rejects_invalid_sha256_digests
    service = PackagedUpdateService.new
    error = assert_raises(RuntimeError) do
      service.send(:validate_asset!, {
        'url' => 'https://downloads.example.invalid/slovoklad',
        'sha256' => 'not-a-digest'
      })
    end
    assert_includes error.message, 'SHA-256'
  end

  def test_replaces_unix_executable_atomically_without_a_helper
    service = PackagedUpdateService.new
    skip 'Unix-only atomic replacement path' if service.send(:windows_platform?)
    Dir.mktmpdir do |directory|
      target = File.join(directory, 'slovoklad')
      temporary = File.join(directory, '.slovoklad-update')
      File.write(target, 'old executable')
      File.write(temporary, 'new executable')

      result = service.send(:replace_unix_executable!, temporary, target)

      assert_equal 'new executable', File.read(target)
      refute File.exist?(temporary)
      assert_equal target, result
    end
  end

  def test_quotes_windows_arguments
    service = PackagedUpdateService.new
    assert_equal '"C:\\Program Files\\SlovoKlad\\library.json"',
                 service.send(:quote_windows_argument, 'C:\\Program Files\\SlovoKlad\\library.json')
  end
end
