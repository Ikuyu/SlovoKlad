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

  def test_uses_explicit_tebako_v2_package_path
    service = PackagedUpdateService.new

    Dir.mktmpdir do |directory|
      package = File.join(directory, 'slovoklad')
      File.write(package, 'package')

      ENV.stub(:[], ->(key) { key == 'TEBAKO_PACKAGE_PATH' ? package : nil }) do
        assert_equal package, service.send(:original_launcher_path)
      end
    end
  end

  def test_fails_closed_when_tebako_v2_package_path_is_missing
    service = PackagedUpdateService.new

    ENV.stub(:[], ->(_key) { nil }) do
      error = assert_raises(RuntimeError) do
        service.send(:original_launcher_path)
      end
      assert_includes error.message, 'TEBAKO_PACKAGE_PATH'
    end
  end

  def test_fails_closed_when_tebako_v2_package_path_is_not_a_file
    service = PackagedUpdateService.new

    ENV.stub(:[], ->(key) { key == 'TEBAKO_PACKAGE_PATH' ? '/missing/slovoklad' : nil }) do
      error = assert_raises(RuntimeError) do
        service.send(:original_launcher_path)
      end
      assert_includes error.message, 'existing SlovoKlad package'
    end
  end

  def test_never_falls_back_to_process_argv0
    service = PackagedUpdateService.new

    Dir.mktmpdir do |directory|
      runtime = File.join(directory, 'shared-tebako-runtime')
      File.write(runtime, 'runtime')

      Process.stub(:argv0, runtime) do
        ENV.stub(:[], ->(_key) { nil }) do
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

  def test_update_flow_replaces_the_tebako_package_not_a_runtime
    service = PackagedUpdateService.new
    skip 'Unix-only update flow' if service.send(:windows_platform?)

    Dir.mktmpdir do |directory|
      package = File.join(directory, 'slovoklad-package')
      runtime = File.join(directory, 'shared-tebako-runtime')
      temporary = File.join(directory, '.slovoklad-update')
      File.write(package, 'old package')
      File.write(runtime, 'shared runtime')

      platform = PackagedUpdateService.platform_key
      manifest = {
        'version' => '99.0.0',
        'platforms' => {
          platform => {
            'url' => 'https://downloads.example.invalid/slovoklad',
            'sha256' => 'a' * 64
          }
        }
      }

      ENV.stub(:[], ->(key) { key == 'TEBAKO_PACKAGE_PATH' ? package : nil }) do
        service.stub(:fetch_json, manifest) do
          service.stub(:current_application_version, Gem::Version.new('1.0.0')) do
            service.stub(:download_executable, ->(_asset, _target) {
              File.write(temporary, 'new package')
              temporary
            }) do
              result = service.update!

              assert_equal :replaced, result.status
              assert_equal 'new package', File.read(package)
              assert_equal 'shared runtime', File.read(runtime)
              refute File.exist?(temporary)
            end
          end
        end
      end
    end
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
