require 'minitest/autorun'
require_relative '../models/packaged_update_service'

class PackagedUpdateServiceTest < Minitest::Test
  def test_defaults_to_the_public_github_latest_release_api
    previous = ENV.delete('SLOVOKLAD_UPDATE_MANIFEST_URL')
    service = PackagedUpdateService.new

    assert_equal PackagedUpdateService::GITHUB_LATEST_RELEASE_URL,
                 service.send(:manifest_url)
  ensure
    ENV['SLOVOKLAD_UPDATE_MANIFEST_URL'] = previous if previous
  end

  def test_loads_manifest_asset_from_latest_github_release
    service = PackagedUpdateService.new
    release_url = PackagedUpdateService::GITHUB_LATEST_RELEASE_URL
    manifest_url = 'https://github.com/Ikuyu/SlovoKlad/releases/download/v1.0.0/update-manifest.json'
    release = {
      'assets' => [
        { 'name' => 'slovoklad-linux-x86_64',
          'browser_download_url' => 'https://github.com/Ikuyu/SlovoKlad/releases/download/v1.0.0/slovoklad-linux-x86_64' },
        { 'name' => 'update-manifest.json', 'browser_download_url' => manifest_url }
      ]
    }
    manifest = { 'version' => '1.0.0', 'platforms' => {} }

    service.stub(:fetch_json, lambda { |url|
      url == release_url ? release : (url == manifest_url ? manifest : flunk("Unexpected URL: #{url}"))
    }) do
      assert_equal manifest, service.send(:fetch_latest_manifest, release_url)
    end
  end

  def test_reports_missing_manifest_asset_in_latest_release
    service = PackagedUpdateService.new
    service.stub(:fetch_json, { 'assets' => [] }) do
      error = assert_raises(RuntimeError) do
        service.send(:fetch_latest_manifest, PackagedUpdateService::GITHUB_LATEST_RELEASE_URL)
      end
      assert_includes error.message, 'update-manifest.json'
    end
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
