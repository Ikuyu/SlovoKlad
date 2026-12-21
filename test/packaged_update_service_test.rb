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

  def test_uses_only_the_explicit_tebako_launcher_path
    service = PackagedUpdateService.new

    Dir.mktmpdir do |directory|
      launcher = File.join(directory, 'expected-update')
      File.write(launcher, 'launcher')

      ENV.stub(:[], ->(key) { key == 'TEBAKO_LAUNCHER_PATH' ? launcher : nil }) do
        assert_equal File.realpath(launcher), service.send(:original_launcher_path)
      end
    end
  end

  def test_fails_closed_when_tebako_launcher_path_is_not_provided
    service = PackagedUpdateService.new

    ENV.stub(:[], ->(key) { nil }) do
      error = assert_raises(RuntimeError) do
        service.send(:original_launcher_path)
      end
      assert_includes error.message, 'Tebako did not provide the original launcher path'
    end
  end

  def test_fails_closed_when_tebako_launcher_path_does_not_exist
    service = PackagedUpdateService.new

    Dir.mktmpdir do |directory|
      missing_launcher = File.join(directory, 'missing-update')
      ENV.stub(:[], ->(key) { key == 'TEBAKO_LAUNCHER_PATH' ? missing_launcher : nil }) do
        error = assert_raises(RuntimeError) do
          service.send(:original_launcher_path)
        end
        assert_includes error.message, 'does not identify a file'
      end
    end
  end

  def test_never_uses_process_argv0_as_a_launcher_fallback
    service = PackagedUpdateService.new

    Dir.mktmpdir do |directory|
      runtime = File.join(directory, 'tebako-runtime')
      File.write(runtime, 'shared runtime')

      Process.stub(:argv0, runtime) do
        ENV.stub(:[], ->(key) { nil }) do
          assert_raises(RuntimeError) { service.send(:original_launcher_path) }
        end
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
