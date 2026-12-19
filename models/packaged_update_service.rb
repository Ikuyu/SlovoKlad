require 'base64'
require 'digest'
require 'fiddle'
require 'fileutils'
require 'json'
require 'net/http'
require 'rbconfig'
require 'securerandom'
require 'tmpdir'
require 'uri'
require 'yaml'
require 'rubygems/version'

class PackagedUpdateService
  APP_ROOT = if Object.const_defined?(:APP_ROOT)
                ::APP_ROOT
              else
                begin
                  File.realpath(File.expand_path('..', __dir__))
                rescue SystemCallError
                  File.expand_path('..', __dir__)
                end
              end.freeze

  GITHUB_LATEST_RELEASE_URL = 'https://api.github.com/repos/Ikuyu/SlovoKlad/releases/latest'.freeze
  UPDATE_MANIFEST_ASSET_NAME = 'update-manifest.json'.freeze
  HTTP_OPEN_TIMEOUT = 10
  HTTP_READ_TIMEOUT = 30
  MAX_REDIRECTS = 5
  MAX_DOWNLOAD_BYTES = 500 * 1024 * 1024
  MAX_MANIFEST_BYTES = 1024 * 1024

  Result = Struct.new(:status, :version, :error, :executable_path, keyword_init: true)

  def check
    update_data = load_update_data
    return update_data if update_data.is_a?(Result)

    Result.new(status: :available, version: update_data[:version])
  rescue StandardError => e
    Result.new(status: :error, error: e.message)
  end

  def update!
    update_data = load_update_data
    return update_data if update_data.is_a?(Result)

    target = update_data[:target]
    temporary = download_executable(update_data[:asset], target)
    if windows_platform?
      schedule_windows_replacement(temporary, target)
      Result.new(status: :scheduled, version: update_data[:version])
    else
      # On Linux and macOS, rename atomically replaces the on-disk executable
      # even while this process is running. The caller then execs it in-place.
      replace_unix_executable!(temporary, target)
      Result.new(status: :replaced, version: update_data[:version], executable_path: target)
    end
  rescue StandardError => e
    File.delete(temporary) if defined?(temporary) && temporary && File.file?(temporary)
    Result.new(status: :error, error: e.message)
  end

  def self.platform_key(platform = RUBY_PLATFORM)
    case platform
    when /darwin/
      platform.match?(/arm64|aarch64/) ? 'macos-arm64' : 'macos-x86_64'
    when /linux/
      platform.match?(/aarch64|arm64/) ? 'linux-aarch64' : 'linux-x86_64'
    when /mingw|mswin|cygwin/
      'windows-x86_64'
    else
      raise "Unsupported executable update platform: #{platform}"
    end
  end

  private

  def manifest_url
    ENV['SLOVOKLAD_UPDATE_MANIFEST_URL'].to_s.strip.then do |value|
      value.empty? ? GITHUB_LATEST_RELEASE_URL : value
    end
  end

  def load_update_data
    url = manifest_url
    return Result.new(status: :not_configured) if url.empty?

    manifest = fetch_latest_manifest(url)
    version = manifest.fetch('version').to_s.sub(/\Av/i, '')
    latest_version = Gem::Version.new(version)
    current_version = current_application_version
    return Result.new(status: :current) unless latest_version > current_version

    platform = self.class.platform_key
    asset = manifest.fetch('platforms').fetch(platform)
    validate_asset!(asset)
    target = executable_path

    {
      version: version,
      asset: asset,
      target: target
    }
  end


  def fetch_latest_manifest(url)
    return fetch_json(url) unless url == GITHUB_LATEST_RELEASE_URL

    release = fetch_json(url)
    manifest_asset = Array(release.fetch('assets')).find do |asset|
      asset['name'] == UPDATE_MANIFEST_ASSET_NAME
    end
    raise 'The latest GitHub Release does not contain update-manifest.json.' unless manifest_asset

    manifest_url = manifest_asset.fetch('browser_download_url').to_s
    fetch_json(manifest_url)
  end

  def current_application_version
    metadata_path = File.join(APP_ROOT, 'app_info.yml')
    metadata = YAML.safe_load(File.read(metadata_path), permitted_classes: [], aliases: false) || {}
    Gem::Version.new(metadata.fetch('app_version').to_s.sub(/\Av/i, ''))
  end

  def validate_asset!(asset)
    raise 'Update manifest platform entry must be an object.' unless asset.is_a?(Hash)

    url = URI(asset.fetch('url').to_s)
    raise 'Update download URL must use HTTPS.' unless url.is_a?(URI::HTTPS)

    digest = asset.fetch('sha256').to_s
    raise 'Update manifest contains an invalid SHA-256 digest.' unless digest.match?(/\A[0-9a-f]{64}\z/i)

    true
  rescue URI::InvalidURIError
    raise 'Update manifest contains an invalid download URL.'
  end

  def fetch_json(url, redirects = 0)
    response = request_https(url, redirects)
    raise "Update manifest request failed (HTTP #{response.code})." unless response.is_a?(Net::HTTPSuccess)
    raise 'Update manifest exceeds the allowed size.' if response.body.to_s.bytesize > MAX_MANIFEST_BYTES

    parsed = JSON.parse(response.body)
    raise 'Update manifest must contain a JSON object.' unless parsed.is_a?(Hash)

    parsed
  end

  def request_https(url, redirects = 0)
    uri = URI(url.to_s)
    raise 'Update URL must use HTTPS.' unless uri.is_a?(URI::HTTPS)
    raise 'Too many redirects while checking for updates.' if redirects > MAX_REDIRECTS

    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/json, application/octet-stream'
    request['User-Agent'] = 'SlovoKlad-Updater'

    response = Net::HTTP.start(
      uri.host,
      uri.port,
      use_ssl: true,
      open_timeout: HTTP_OPEN_TIMEOUT,
      read_timeout: HTTP_READ_TIMEOUT
    ) { |http| http.request(request) }

    if response.is_a?(Net::HTTPRedirection)
      location = response['location']
      raise 'Update server returned a redirect without a location.' if location.to_s.empty?

      return request_https(URI.join(uri.to_s, location).to_s, redirects + 1)
    end

    response
  end

  def download_executable(asset, target)
    target_directory = File.dirname(target)
    temporary = File.join(
      target_directory,
      ".slovoklad-update-#{SecureRandom.hex(10)}#{File.extname(target)}"
    )

    uri = URI(asset.fetch('url').to_s)
    download_to(uri, temporary)
    expected_digest = asset.fetch('sha256').to_s.downcase
    actual_digest = Digest::SHA256.file(temporary).hexdigest
    raise 'Downloaded executable failed SHA-256 verification.' unless actual_digest == expected_digest

    unless RbConfig::CONFIG['host_os'].match?(/mswin|mingw|cygwin/i)
      File.chmod(File.stat(target).mode & 0o777, temporary)
    end
    temporary
  rescue StandardError
    File.delete(temporary) if defined?(temporary) && temporary && File.file?(temporary)
    raise
  end

  def download_to(uri, target, redirects = 0)
    raise 'Too many redirects while downloading the update.' if redirects > MAX_REDIRECTS
    raise 'Update download URL must use HTTPS.' unless uri.is_a?(URI::HTTPS)

    request = Net::HTTP::Get.new(uri)
    request['User-Agent'] = 'SlovoKlad-Updater'

    redirect_uri = nil
    Net::HTTP.start(
      uri.host,
      uri.port,
      use_ssl: true,
      open_timeout: HTTP_OPEN_TIMEOUT,
      read_timeout: HTTP_READ_TIMEOUT
    ) do |http|
      http.request(request) do |response|
        if response.is_a?(Net::HTTPRedirection)
          location = response['location']
          raise 'Update server returned a redirect without a location.' if location.to_s.empty?

          redirect_uri = URI.join(uri.to_s, location)
        elsif response.is_a?(Net::HTTPSuccess)
          if response.content_length && response.content_length > MAX_DOWNLOAD_BYTES
            raise 'The update executable exceeds the allowed download size.'
          end

          total_bytes = 0
          File.open(target, File::WRONLY | File::CREAT | File::EXCL | File::BINARY, 0o700) do |file|
            response.read_body do |chunk|
              total_bytes += chunk.bytesize
              raise 'The update executable exceeds the allowed download size.' if total_bytes > MAX_DOWNLOAD_BYTES

              file.write(chunk)
            end
            file.flush
            file.fsync
          end
        else
          raise "Executable download failed (HTTP #{response.code})."
        end
      end
    end

    return download_to(redirect_uri, target, redirects + 1) if redirect_uri

    true
  end

  def executable_path
    host_os = RbConfig::CONFIG['host_os']

    path = if host_os.match?(/linux/i)
             File.realpath('/proc/self/exe')
           elsif host_os.match?(/darwin/i)
             macos_executable_path
           elsif host_os.match?(/mswin|mingw|cygwin/i)
             windows_executable_path
           else
             raise "Cannot locate the running SlovoKlad executable on #{host_os}."
           end

    raise 'Could not locate the running SlovoKlad executable.' unless File.file?(path)

    File.realpath(path)
  end

  def macos_executable_path
    handle = Fiddle.dlopen(nil)
    function = Fiddle::Function.new(
      handle['_NSGetExecutablePath'],
      [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP],
      Fiddle::TYPE_INT
    )

    size_pointer = Fiddle::Pointer.malloc(4)
    size_pointer[0, 4] = [4096].pack('L')
    buffer = Fiddle::Pointer.malloc(4096)
    result = function.call(buffer, size_pointer)

    if result != 0
      required_size = size_pointer[0, 4].unpack1('L')
      buffer = Fiddle::Pointer.malloc(required_size)
      size_pointer[0, 4] = [required_size].pack('L')
      result = function.call(buffer, size_pointer)
    end

    raise 'macOS did not return the executable path.' unless result.zero?

    buffer.to_s
  end

  def windows_executable_path
    handle = Fiddle.dlopen('kernel32.dll')
    function = Fiddle::Function.new(
      handle['GetModuleFileNameW'],
      [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG],
      Fiddle::TYPE_LONG
    )

    buffer = Fiddle::Pointer.malloc(32_768 * 2)
    length = function.call(0, buffer, 32_768)
    raise 'Windows did not return the executable path.' if length.zero? || length >= 32_768

    buffer[0, length * 2].force_encoding(Encoding::UTF_16LE).encode(Encoding::UTF_8)
  end

  def replace_unix_executable!(temporary, target)
    File.rename(temporary, target)
    target
  end

  def windows_platform?
    RbConfig::CONFIG['host_os'].match?(/mswin|mingw|cygwin/i)
  end

  def schedule_windows_replacement(temporary, target)
    helper = File.join(Dir.tmpdir, "slovoklad-update-#{Process.pid}-#{SecureRandom.hex(8)}.ps1")
    encoded_arguments = Base64.strict_encode64(original_application_arguments.map { |argument| quote_windows_argument(argument) }.join(' '))
    script = <<~'POWERSHELL'
      $ErrorActionPreference = 'Stop'
      $parentPid = [int]$args[0]
      $target = $args[1]
      $temporary = $args[2]
      $arguments = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($args[3]))

      while (Get-Process -Id $parentPid -ErrorAction SilentlyContinue) {
        Start-Sleep -Milliseconds 250
      }

      try {
        Move-Item -LiteralPath $temporary -Destination $target -Force
        Start-Process -NoNewWindow -FilePath $target -ArgumentList $arguments
      } catch {
        $_ | Out-File -FilePath "$temporary.update.log" -Append
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
      }

      Remove-Item -LiteralPath $MyInvocation.MyCommand.Path -Force -ErrorAction SilentlyContinue
    POWERSHELL

    write_helper(helper, script)
    pid = Process.spawn('powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                        '-File', helper, Process.pid.to_s, target, temporary, encoded_arguments)
    Process.detach(pid)
  rescue StandardError
    File.delete(helper) if defined?(helper) && helper && File.file?(helper)
    raise
  end

  def write_helper(path, content)
    File.open(path, File::WRONLY | File::CREAT | File::EXCL, 0o700) do |file|
      file.write(content)
      file.flush
      file.fsync
    end
  end

  def original_application_arguments
    defined?(APP_ORIGINAL_ARGV) ? APP_ORIGINAL_ARGV : ARGV
  end

  def quote_windows_argument(argument)
    value = argument.to_s
    escaped = +''
    backslashes = 0

    value.each_char do |character|
      if character == '\\'
        backslashes += 1
      elsif character == '"'
        escaped << ('\\' * (backslashes * 2 + 1)) << '"'
        backslashes = 0
      else
        escaped << ('\\' * backslashes) << character
        backslashes = 0
      end
    end

    escaped << ('\\' * (backslashes * 2))
    %("#{escaped}")
  end
end
