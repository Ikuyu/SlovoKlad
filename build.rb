# SLOVOKLAD – BUILD SCRIPT GUIDE
#
# PURPOSE
#
# The build.rb script prepares and packages Slovoklad as a
# standalone executable using the Tebako compiler.
#
# It automatically scans the project directory and reads
# .gitignore to determine which files should be excluded.
# Files containing local secrets, temporary files, Git data
# and development-related files are also excluded.
#
# The script creates a temporary staging directory containing
# all files required to run the application.
# It then builds a standalone executable for the current
# operating system, including the Ruby runtime.
# Ruby does not need to be installed on the target computer.
#
# REQUIREMENTS
#
# - Ruby installed on the build computer.
# - Tebako CLI installed and available in PATH.
# - Git installed (required for .gitignore processing).
# - A valid .gitignore file in the project directory.
#
# HOW TO USE
#
# 1. Open a terminal in the Slovoklad project directory.
# 2. Make sure Tebako is installed.
# 3. Run the following command:
#
# ruby build.rb
#
# The script will automatically:
#
# - Scan the project files.
# - Read and apply .gitignore rules.
# - Display included and excluded files.
# - Prepare the staging directory.
# - Compile the application for the current OS.
# - Save the executable in the dist directory.
# - Remove the temporary staging directory.
#
# OUTPUT
#
# The generated executable is stored in:
#
# dist/
#
# IMPORTANT
#
# This script builds only for the operating system on which
# it is executed.
#
# To create Windows, macOS and Linux versions, run the build
# process separately in suitable native build environments.
#
# Always review the file inclusion report before distributing
# the executable to ensure all required application resources
# are included.
#
# Make sure that .gitignore does not exclude files required
#
# by Slovoklad at runtime.
#
# Tebako requires a complete Ruby version (x.y.z). The build asks Tebako
# which runtime releases are available and selects the newest version with
# an artifact for the current host platform. Use TEBAKO_RUBY_VERSION only
# when intentionally pinning a specific runtime.

require 'fileutils'
require 'digest'
require 'find'
require 'open3'
require 'set'
require 'time'
require 'json'
require 'net/http'
require 'uri'
require 'rubygems/version'

# ============================================================
# CONFIGURATION
# ============================================================

ROOT_DIR = File.expand_path(__dir__)

DIST_DIR = File.join(ROOT_DIR, 'dist')
STAGING_DIR = File.join(ROOT_DIR, 'dist_staging')

ENTRY_POINT = 'app.rb'

# Read the runtime releases advertised by Tebako and select the newest
# complete Ruby version that has an artifact for this host platform.
# An explicit environment override is still available for reproducible builds.
def parse_tebako_json(output, description)
  json_start = output.index('{')
  unless json_start
    error("Could not read #{description} from Tebako output.")
    exit(1)
  end

  JSON.parse(output[json_start..])
rescue JSON::ParserError => e
  error("Could not parse #{description}: #{e.message}")
  exit(1)
end

def tebako_host_platform
  output, status = Open3.capture2('tebako', 'info', 'system', '--json')
  unless status.success?
    error('Could not determine the platform reported by Tebako.')
    exit(1)
  end

  platform = parse_tebako_json(output, 'Tebako platform')['platform'].to_s
  if platform.empty?
    error('Tebako did not report a host platform.')
    exit(1)
  end

  platform
end

def github_release(tag)
  uri = URI("https://api.github.com/repos/tamatebako/tebako-runtime-ruby/releases/tags/#{URI.encode_www_form_component(tag)}")
  response = Net::HTTP.start(
    uri.host,
    uri.port,
    use_ssl: true,
    open_timeout: 10,
    read_timeout: 20
  ) do |http|
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/vnd.github+json'
    request['User-Agent'] = 'SlovoKlad-build'
    token = ENV['GITHUB_TOKEN'].to_s.strip
    request['Authorization'] = "Bearer #{token}" unless token.empty?
    http.request(request)
  end

  unless response.is_a?(Net::HTTPSuccess)
    error("Could not inspect Tebako runtime release #{tag} (HTTP #{response.code}).")
    exit(1)
  end

  JSON.parse(response.body)
rescue StandardError => e
  error("Could not retrieve Tebako runtime release #{tag}: #{e.message}")
  exit(1)
end

# Keep the Ruby language version separate from the Tebako runtime/toolchain
# release. The latter selects the published runtime factory artifacts used by
# press; pin it so a stale local cache cannot silently select an older release.
DEFAULT_TEBAKO_RUBY_VERSION = '4.0.10'.freeze
DEFAULT_TEBAKO_RUNTIME_RELEASE = '0.17.26'.freeze

def tebako_ruby_version
  override = ENV.fetch('TEBAKO_RUBY_VERSION', '').strip
  unless override.empty?
    unless override.match?(/\A\d+\.\d+\.\d+\z/)
      error("Invalid TEBAKO_RUBY_VERSION: #{override.inspect}. Expected x.y.z.")
      exit(1)
    end
    info("Using explicitly requested Tebako Ruby runtime: #{override}")
    return override
  end

  info("Using verified Tebako Ruby runtime: #{DEFAULT_TEBAKO_RUBY_VERSION}")
  DEFAULT_TEBAKO_RUBY_VERSION
end

# Files and folders that must never enter the package.
ALWAYS_EXCLUDE = %w[
  .git
  .gitignore
  build.rb
  dist
  dist_staging
].freeze

# Protect local secrets, even if .gitignore is incomplete.
SECRET_PATTERNS = [
  /^\.env(?:\.|$)/,
  /\.pem$/,
  /\.key$/
].freeze

# ============================================================
# TERMINAL COLORS
# ============================================================

CLR_RESET  = "\e[0m"
CLR_BOLD   = "\e[1m"
CLR_GREEN  = "\e[32m"
CLR_YELLOW = "\e[33m"
CLR_BLUE   = "\e[34m"
CLR_RED    = "\e[31m"
CLR_CYAN   = "\e[36m"

def info(message)
  puts "#{CLR_BLUE}INFO#{CLR_RESET} #{message}"
end

def success(message)
  puts "#{CLR_GREEN}OK#{CLR_RESET} #{message}"
end

def warning(message)
  warn "#{CLR_YELLOW}WARNING#{CLR_RESET} #{message}"
end

def error(message)
  warn "#{CLR_RED}ERROR#{CLR_RESET} #{message}"
end


# Run a long operation with the same braille spinner used by install.sh.
# Command output stays quiet during success and is replayed on failure.
def run_with_spinner(message, *command, stdin_data: nil, env: {})
  log = +''
  status = nil
  if $stderr.tty? && ENV.fetch('TERM', '') != 'dumb'
    frames = %w[⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏]
    running = true
    spinner = Thread.new do
      index = 0
      while running
        $stderr.print("\r#{CLR_CYAN}#{frames[index % frames.length]}\e[39m #{message}")
        $stderr.flush
        index += 1
        sleep 0.1
      end
    end
  end

  begin
    stdout, stderr, status = Open3.capture3(env, *command, stdin_data: stdin_data)
    log = [stdout, stderr].reject(&:empty?).join
  ensure
    if defined?(spinner) && spinner
      running = false
      spinner.join
      $stderr.print("\r\e[2K")
      $stderr.flush
    end
  end

  unless status&.success?
    $stderr.write(log) unless log.empty?
  end
  status&.success?
rescue StandardError => e
  if defined?(spinner) && spinner
    running = false
    spinner.join
    $stderr.print("\r\e[2K")
  end
  error("#{message} failed: #{e.message}")
  false
end

def image_magick_command
  return 'magick' if system('magick', '-version', out: File::NULL, err: File::NULL)
  return 'convert' if system('convert', '-version', out: File::NULL, err: File::NULL)

  nil
end

def ensure_command_installed(command, install_instruction)
  windows = RUBY_PLATFORM.match?(/mingw|mswin|cygwin/)

  extensions = if windows
                 ENV.fetch('PATHEXT', '.COM;.EXE;.BAT;.CMD').split(';')
               else
                 ['']
               end

  commands = if windows && File.extname(command).empty?
               extensions.map { |extension| "#{command}#{extension}" }
             else
               [command]
             end

  installed = ENV.fetch('PATH', '').split(File::PATH_SEPARATOR).any? do |directory|
    commands.any? do |candidate|
      path = File.join(directory, candidate)
      File.file?(path) && (windows || File.executable?(path))
    end
  end

  return if installed

  error("#{command} is not installed.")
  puts "Install it first: #{install_instruction}"
  exit(1)
end

# ============================================================
# TEBAKO CHECK
# ============================================================

def tebako_cli_version
  output, error_output, _status = Open3.capture3('tebako', '--version')
  # Some Tebako versions print their version but return a non-zero status
  # for this flag. Trust a clearly reported version, not that exit status.
  "#{output}\n#{error_output}"[/\b(?:version\s*)?v?([0-9]+\.[0-9]+\.[0-9]+)\b/i, 1]
end

def latest_tebako_cli_release
  uri = URI('https://api.github.com/repos/tamatebako/tebako/releases/latest')
  response = Net::HTTP.start(
    uri.host,
    uri.port,
    use_ssl: true,
    open_timeout: 10,
    read_timeout: 20
  ) do |http|
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/vnd.github+json'
    request['User-Agent'] = 'SlovoKlad-build'
    token = ENV['GITHUB_TOKEN'].to_s.strip
    request['Authorization'] = "Bearer #{token}" unless token.empty?
    http.request(request)
  end

  unless response.is_a?(Net::HTTPSuccess)
    error("Could not check the latest Tebako CLI release (HTTP #{response.code}).")
    return nil
  end

  release = JSON.parse(response.body)
  tag = release['tag_name'].to_s
  version = tag.delete_prefix('v')
  unless version.match?(/\A\d+\.\d+\.\d+\z/)
    error("Unexpected latest Tebako release tag: #{tag.inspect}.")
    return nil
  end

  assets_by_name = Array(release['assets']).each_with_object({}) do |asset, assets|
    assets[asset['name'].to_s] = asset
  end
  required_assets = %w[SHA256SUMS manifest.json]
  missing_assets = required_assets.reject do |name|
    asset = assets_by_name[name]
    asset && asset['state'] == 'uploaded' && asset['size'].to_i.positive?
  end

  {
    version: version,
    tag: tag,
    missing_assets: missing_assets
  }
rescue StandardError => e
  error("Could not check the latest Tebako CLI release: #{e.message}")
  nil
end

def download_https_text(uri, max_redirects: 5)
  current_uri = uri

  max_redirects.times do
    unless current_uri.is_a?(URI::HTTPS)
      raise "Refusing non-HTTPS Tebako download URL: #{current_uri}"
    end

    response = Net::HTTP.start(
      current_uri.host,
      current_uri.port,
      use_ssl: true,
      open_timeout: 10,
      read_timeout: 30
    ) do |http|
      request = Net::HTTP::Get.new(current_uri)
      request['User-Agent'] = 'SlovoKlad-build'
      http.request(request)
    end

    return response if response.is_a?(Net::HTTPSuccess)

    if response.is_a?(Net::HTTPRedirection) && response['location']
      current_uri = URI.join(current_uri.to_s, response['location'])
      next
    end

    raise "Could not download #{uri} (HTTP #{response.code})."
  end

  raise "Too many redirects while downloading #{uri}."
rescue StandardError => e
  raise "Could not download #{uri}: #{e.message}"
end

def tebako_executable_path
  executable_names = if RUBY_PLATFORM.match?(/mingw|mswin|cygwin/)
                       ENV.fetch('PATHEXT', '.COM;.EXE;.BAT;.CMD')
                          .split(';')
                          .map { |extension| "tebako#{extension}" }
                     else
                       ['tebako']
                     end

  ENV.fetch('PATH', '').split(File::PATH_SEPARATOR).each do |directory|
    executable_names.each do |name|
      candidate = File.join(directory, name)
      return candidate if File.file?(candidate) &&
                          (RUBY_PLATFORM.match?(/mingw|mswin|cygwin/) || File.executable?(candidate))
    end
  end

  nil
end

def restore_tebako_cli(backup_path, install_dir)
  fallback_path = File.join(install_dir, 'tebako')
  FileUtils.mkdir_p(install_dir)
  FileUtils.cp(backup_path, fallback_path)
  FileUtils.chmod(0o755, fallback_path) unless RUBY_PLATFORM.match?(/mingw|mswin|cygwin/)
  ENV['PATH'] = [install_dir, ENV.fetch('PATH', '')].reject(&:empty?).join(File::PATH_SEPARATOR)
  tebako_cli_version
end

def install_latest_tebako_cli
  current = tebako_cli_version
  unless current
    error('Could not determine the installed Tebako CLI version.')
    exit(1)
  end

  release = latest_tebako_cli_release
  unless release
    warning("Could not verify the latest Tebako release. Continuing with installed Tebako #{current}.")
    return
  end

  latest = release[:version]
  if Gem::Version.new(current) >= Gem::Version.new(latest)
    info("Tebako CLI is up to date (#{current}).")
    return
  end

  unless release[:missing_assets].empty?
    warning(
      "Tebako #{latest} is not ready for installation; missing " \
      "#{release[:missing_assets].join(', ')}. Continuing with Tebako #{current}."
    )
    return
  end

  if RUBY_PLATFORM.match?(/mingw|mswin|cygwin/)
    warning(
      "Tebako #{latest} is available, but automatic CLI updates on Windows are not supported. " \
      "Continuing with installed Tebako #{current}."
    )
    puts 'Update Tebako with its official Windows installer when convenient.'
    puts 'https://github.com/tamatebako/tebako/releases/latest'
    return
  end

  install_dir = File.join(Dir.home, '.local', 'bin')
  FileUtils.mkdir_p(install_dir)

  active_executable = tebako_executable_path
  unless active_executable
    warning("Could not locate the installed Tebako executable for backup. Continuing with #{current}.")
    return
  end

  # Preserve the last working CLI before the installer can replace it.
  # Keep the versioned copy after a successful upgrade as the rollback point.
  backup_path = File.join(install_dir, "tebako-#{current}")
  begin
    FileUtils.cp(File.realpath(active_executable), backup_path)
    FileUtils.chmod(0o755, backup_path)
  rescue StandardError => e
    warning("Could not preserve Tebako #{current} as a fallback (#{e.message}). Skipping upgrade.")
    return
  end

  info("Trying Tebako update from #{current} to #{latest}...")
  begin
    installer_uri = URI('https://tebako.org/install.sh')
    response = download_https_text(installer_uri)

    update_env = {
      # The installer uses the GitHub release tag, including its leading "v".
      'TEBAKO_VERSION' => release[:tag],
      'PATH' => [install_dir, ENV.fetch('PATH', '')].reject(&:empty?).join(File::PATH_SEPARATOR)
    }
    update_ok = run_with_spinner("Updating Tebako CLI to #{latest}", 'sh',
                                 stdin_data: response.body, env: update_env)
    stderr = ''
  rescue StandardError => e
    warning("Tebako #{latest} update could not be completed (#{e.message}). Restoring Tebako #{current}.")
    restored = restore_tebako_cli(backup_path, install_dir)
    unless restored == current
      error("Could not restore Tebako #{current}; expected #{current}, found #{restored || 'unknown'}.")
      exit(1)
    end
    success("Continuing with fallback Tebako #{restored}.")
    return
  end

  begin
    ENV['PATH'] = [install_dir, ENV.fetch('PATH', '')].reject(&:empty?).join(File::PATH_SEPARATOR)
    updated = tebako_cli_version
  rescue StandardError => e
    warning("Could not verify the installed Tebako version (#{e.message}). Restoring Tebako #{current}.")
    restored = restore_tebako_cli(backup_path, install_dir)
    unless restored == current
      error("Could not restore Tebako #{current}; expected #{current}, found #{restored || 'unknown'}.")
      exit(1)
    end
    success("Continuing with fallback Tebako #{restored}.")
    return
  end

  unless update_ok && updated == latest
    warning(
      "Tebako #{latest} could not be installed and verified. " \
      "Restoring the previous working version #{current}. Installer output: #{stderr.strip}"
    )
    restored = restore_tebako_cli(backup_path, install_dir)
    unless restored == current
      error("Could not restore Tebako #{current}; expected #{current}, found #{restored || 'unknown'}.")
      exit(1)
    end
    success("Continuing with fallback Tebako #{restored}.")
    return
  end

  success("Tebako CLI updated to #{updated}. Previous version #{current} is preserved at #{backup_path}.")
end

def prepare_gem_executable_path
  # The official Tebako installer places its CLI in ~/.local/bin. Keep that
  # directory ahead of RubyGems' executable directories: otherwise an older
  # gem-installed `tebako` shadows the freshly updated standalone CLI on the
  # next build invocation.
  install_dir = File.join(Dir.home, '.local', 'bin')

  # `gem install` can also place executables outside the current PATH.
  # Retain those locations as fallbacks for machines using a gem installation.
  gem_bin = begin
    File.dirname(Gem.bin_path('tebako', 'tebako'))
  rescue Gem::GemNotFoundException
    nil
  end

  ENV['PATH'] = [install_dir, gem_bin, Gem.bindir, ENV.fetch('PATH', '')]
              .compact.reject(&:empty?).uniq.join(File::PATH_SEPARATOR)
end

# Keep each Ruby runtime in its own SlovoKlad build cache. This prevents
# artifacts left by a different Ruby version (or by Tebako's shared
# ~/.tebako cache) from being reused accidentally. Set TEBAKO_HOME explicitly
# to use a disposable cache for a clean build or another custom location.
def configure_tebako_build_store(ruby_version)
  return unless ENV['TEBAKO_HOME'].to_s.strip.empty?

  build_store = File.join(Dir.home, '.tebako-slovoklad-build', "ruby-#{ruby_version}")
  ENV['TEBAKO_HOME'] = build_store
  info("Using isolated Tebako build store: #{build_store}")
end

def ensure_tebako_installed
  # --version is not a reliable health check for all Tebako CLI releases.
  return if system('tebako', 'info', 'system', '--json', out: File::NULL, err: File::NULL)

  error('Tebako CLI was not found or could not run its system-info command.')
  puts 'Install instructions: https://www.tebako.org/docs/guides/install/'
  exit(1)
end

# ============================================================
# APPLICATION NAME
# ============================================================

def application_name
  path = File.join(ROOT_DIR, 'app_info.yml')

  return 'slovoklad' unless File.file?(path)

  require 'yaml'
  data = YAML.safe_load_file(path) || {}

  name = data['app_name'].to_s
  name = 'slovoklad' if name.empty?

  name.downcase.gsub(/[^a-z0-9_-]+/, '_')
rescue StandardError => e
  error("Could not read app_info.yml: #{e.message}")
  exit(1)
end

# ============================================================
# PROJECT SCANNER
# ============================================================

def excluded_manually?(relative_path)
  parts = relative_path.split('/')

  return true if parts.any? { |part| ALWAYS_EXCLUDE.include?(part) }
  return true if parts.any? { |part| part == '.DS_Store' }
  return true if parts.any? { |part| part.start_with?('.env') }

  SECRET_PATTERNS.any? { |pattern| relative_path.match?(pattern) }
end

def scan_project
  info('Scanning project files...')

  files = []

  Find.find(ROOT_DIR) do |path|
    next if path == ROOT_DIR

    relative = path.delete_prefix("#{ROOT_DIR}#{File::SEPARATOR}").tr('\\', '/')

    if File.directory?(path)
      next unless ALWAYS_EXCLUDE.include?(File.basename(path))

      Find.prune

    end

    next unless File.file?(path)
    next if File.symlink?(path)

    files << relative unless excluded_manually?(relative)
  end

  files.sort
end

# ============================================================
# GITIGNORE FILTER
# ============================================================

def filter_gitignored(files)
  gitignore = File.join(ROOT_DIR, '.gitignore')

  unless File.file?(gitignore)
    warning('.gitignore was not found. No Git ignore rules will be applied.')
    return files
  end

  info('Checking .gitignore rules...')

  input = files.join("\0") + "\0"

  stdout, stderr, status = Open3.capture3(
    'git',
    '-C', ROOT_DIR,
    'check-ignore',
    '--no-index',
    '-z',
    '--stdin',
    stdin_data: input
  )

  # Exit code 1 means no matching ignored files.
  unless status.success? || status.exitstatus == 1
    error("Git ignore check failed: #{stderr}")
    exit(1)
  end

  ignored = stdout.split("\0").to_set

  included = files.reject { |file| ignored.include?(file) }
  excluded = files.select { |file| ignored.include?(file) }

  [included, excluded]
rescue Errno::ENOENT
  error('Git is required to interpret .gitignore correctly.')
  exit(1)
end

# ============================================================
# STAGING DIRECTORY
# ============================================================

def prepare_staging_directory
  FileUtils.rm_rf(STAGING_DIR)
  FileUtils.mkdir_p(STAGING_DIR)

  files = scan_project
  included, ignored = filter_gitignored(files)

  puts
  puts "#{CLR_BOLD}PROJECT SCAN#{CLR_RESET}"
  puts "Files found:       #{files.size}"
  puts "Included:          #{included.size}"
  puts "Excluded:          #{files.size - included.size}"

  puts
  puts "#{CLR_GREEN}FILES INCLUDED#{CLR_RESET}"

  included.each do |relative|
    puts "  + #{relative}"

    source = File.join(ROOT_DIR, relative)
    destination = File.join(STAGING_DIR, relative)

    FileUtils.mkdir_p(File.dirname(destination))
    FileUtils.cp(source, destination, preserve: true)
  end

  # Bundle FriBidi beside the Ruby sources. RatinField loads it through FFI,
  # so relying on a Homebrew/system installation at end-user runtime is unsafe.
  native_dir = File.join(STAGING_DIR, 'lib', 'native')
  FileUtils.mkdir_p(native_dir)
  native_library = case current_platform
                   when 'macos'
                     prefix, status = Open3.capture2('brew', '--prefix', 'fribidi')
                     File.join(prefix.strip, 'lib', 'libfribidi.dylib') if status.success?
                   when 'linux'
                     candidates = %w[/usr/lib/x86_64-linux-gnu/libfribidi.so.0
                                     /usr/lib/aarch64-linux-gnu/libfribidi.so.0
                                     /usr/lib64/libfribidi.so.0
                                     /usr/lib/libfribidi.so.0]
                     candidates.find { |path| File.file?(path) }
                   when 'windows'
                     ENV['FRIBIDI_LIBRARY']
                   end

  unless native_library && File.file?(native_library)
    error('FriBidi native library was not found. Install FriBidi before building (or set FRIBIDI_LIBRARY on Windows).')
    exit(1)
  end

  native_filename = case current_platform
                    when 'macos' then 'libfribidi.dylib'
                    when 'linux' then 'libfribidi.so.0'
                    when 'windows' then 'libfribidi-0.dll'
                    end
  staged_library = File.join(native_dir, native_filename)
  FileUtils.cp(File.realpath(native_library), staged_library)

  # Homebrew ships some Mach-O libraries read-only. Tebako's macOS
  # packaging step strips native libraries and re-applies an ad-hoc
  # signature, so make our private staging copy writable without changing
  # the Homebrew installation itself.
  FileUtils.chmod(0o644, staged_library) if current_platform == 'macos'

  success("Bundled FriBidi native library: #{native_filename}")

  # This marker lets the packaged application distinguish a Tebako build
  # from a source checkout even when Ruby reports its virtual stub.rb path.
  File.write(File.join(STAGING_DIR, 'slovoklad-packaged-build.flag'), '1')

  puts
  puts "#{CLR_YELLOW}FILES EXCLUDED#{CLR_RESET}"

  ignored.each do |relative|
    puts "  - #{relative} (.gitignore)"
  end

  puts
  success('Staging directory prepared.')

  unless included.include?(ENTRY_POINT)
    error("Entry point #{ENTRY_POINT} is missing from the staging directory.")
    exit(1)
  end

  if File.file?(File.join(ROOT_DIR, 'Gemfile')) &&
     !included.include?('Gemfile.lock')
    warning('Gemfile.lock is missing or excluded. Check dependency reproducibility.')
  end
end

# ============================================================
# NATIVE PLATFORM DETECTION
# ============================================================

def current_platform
  case RUBY_PLATFORM
  when /darwin/
    'macos'
  when /linux/
    'linux'
  when /mingw|mswin|cygwin/
    'windows'
  else
    error("Unsupported host platform: #{RUBY_PLATFORM}")
    exit(1)
  end
end

def prepare_icon_assets
  platform = current_platform
  source = File.join(ROOT_DIR, 'assets', 'logo.svg')
  platform_dir = File.join(DIST_DIR, platform)

  unless File.file?(source)
    error("Application logo not found: #{source}")
    exit(1)
  end

  FileUtils.mkdir_p(platform_dir)

  info("Preparing #{platform} application icon...")

  case platform
  when 'macos'
    iconset = File.join(platform_dir, 'Slovoklad.iconset')
    output = File.join(platform_dir, 'Slovoklad.icns')

    FileUtils.rm_rf(iconset)
    FileUtils.mkdir_p(iconset)

    sizes = {
      'icon_16x16.png' => 16,
      'icon_16x16@2x.png' => 32,
      'icon_32x32.png' => 32,
      'icon_32x32@2x.png' => 64,
      'icon_128x128.png' => 128,
      'icon_128x128@2x.png' => 256,
      'icon_256x256.png' => 256,
      'icon_256x256@2x.png' => 512,
      'icon_512x512.png' => 512,
      'icon_512x512@2x.png' => 1024
    }

    sizes.each do |filename, size|
      destination = File.join(iconset, filename)

      next if run_with_spinner("Generating macOS icon #{size}×#{size}", 
        image_magick_command,
        '-background', 'none',
        source,
        '-resize', "#{size}x#{size}",
        '-gravity', 'center',
        '-extent', "#{size}x#{size}",
        destination
      )

      error("Could not generate icon: #{filename}")
      exit(1)
    end

    unless run_with_spinner('Creating macOS ICNS icon', 'iconutil', '-c', 'icns', iconset, '-o', output)
      error('Could not create the macOS ICNS icon.')
      exit(1)
    end

    FileUtils.rm_rf(iconset)

  when 'windows'
    output = File.join(platform_dir, 'Slovoklad.ico')

    unless run_with_spinner('Generating Windows application icon',
      image_magick_command,
      '-background', 'none',
      source,
      '-resize', '256x256',
      '-gravity', 'center',
      '-extent', '256x256',
      '-define', 'icon:auto-resize=256,128,64,48,32,16',
      output
    )
      error('Could not create the Windows ICO icon.')
      exit(1)
    end

  when 'linux'
    output = File.join(platform_dir, 'Slovoklad.png')

    unless run_with_spinner('Generating Linux application icon',
      image_magick_command,
      '-background', 'none',
      source,
      '-resize', '512x512',
      '-gravity', 'center',
      '-extent', '512x512',
      output
    )
      error('Could not create the Linux PNG icon.')
      exit(1)
    end
  end

  success("Application icon prepared: #{output}")
end

def create_macos_app_bundle
  return unless current_platform == 'macos'

  platform_dir = File.join(DIST_DIR, 'macos')
  executable = File.join(platform_dir, application_name)
  icon = File.join(platform_dir, 'Slovoklad.icns')

  app_bundle = File.join(platform_dir, 'Slovoklad.app')
  contents = File.join(app_bundle, 'Contents')
  macos_dir = File.join(contents, 'MacOS')
  resources_dir = File.join(contents, 'Resources')

  unless File.file?(executable) && File.file?(icon)
    error('Executable or ICNS icon is missing. Cannot create macOS app bundle.')
    exit(1)
  end

  info('Creating macOS application bundle...')

  FileUtils.rm_rf(app_bundle)
  FileUtils.mkdir_p(macos_dir)
  FileUtils.mkdir_p(resources_dir)

  # Keep the actual Tebako executable inside the app bundle so the .app
  # remains self-contained when install.sh moves it to /Applications.
  bundled_executable = File.join(macos_dir, "#{application_name}-bin")
  FileUtils.cp(executable, bundled_executable)
  FileUtils.chmod(0o755, bundled_executable)

  FileUtils.cp(icon, File.join(resources_dir, 'Slovoklad.icns'))

  launcher = <<~'BASH'
    #!/bin/bash

    script_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
    executable="$script_dir/__BUNDLED_EXECUTABLE__"

    if [ -d "/Applications/iTerm.app" ] || [ -d "$HOME/Applications/iTerm.app" ]; then
      open -a iTerm "$executable"
    elif [ -d "/Applications/Ghostty.app" ] || [ -d "$HOME/Applications/Ghostty.app" ]; then
      open -a Ghostty --args -e "$executable"
    else
      osascript -e 'display alert "No suitable terminal found" message "Install iTerm2 or Ghostty to launch SlovoKlad."'
    fi
  BASH

  launcher = launcher.sub('__BUNDLED_EXECUTABLE__', "#{application_name}-bin")

  launcher_path = File.join(macos_dir, application_name)
  File.write(launcher_path, launcher)
  FileUtils.chmod(0o755, launcher_path)

  identifier = "org.slovoklad.#{application_name}"

  plist = <<~PLIST
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
      "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>CFBundleExecutable</key>
      <string>#{application_name}</string>
      <key>CFBundleIdentifier</key>
      <string>#{identifier}</string>
      <key>CFBundleName</key>
      <string>SlovoKlad</string>
      <key>CFBundleDisplayName</key>
      <string>SlovoKlad</string>
      <key>CFBundlePackageType</key>
      <string>APPL</string>
      <key>CFBundleIconFile</key>
      <string>Slovoklad</string>
      <key>CFBundleInfoDictionaryVersion</key>
      <string>6.0</string>
      <key>NSHighResolutionCapable</key>
      <true/>
    </dict>
    </plist>
  PLIST

  File.write(File.join(contents, 'Info.plist'), plist)

  success("macOS application bundle created: #{app_bundle}")
end


def create_macos_installer
  return unless current_platform == 'macos'

  platform_dir = File.join(DIST_DIR, 'macos')
  installer = File.join(platform_dir, 'install.sh')

  script = <<~'BASH'
    #!/bin/bash
    set -euo pipefail

    SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
    SOURCE_APP="$SCRIPT_DIR/Slovoklad.app"
    APPLICATIONS_DIR="/Applications"
    TARGET_APP="$APPLICATIONS_DIR/Slovoklad.app"
    TEMP_APP="$APPLICATIONS_DIR/.Slovoklad.app.installing"

    if [ ! -d "$SOURCE_APP" ]; then
      echo "Error: Slovoklad.app was not found next to this installer." >&2
      exit 1
    fi

    echo "Installing SlovoKlad into /Applications..."

    if [ -w "$APPLICATIONS_DIR" ]; then
      rm -rf "$TEMP_APP"
      ditto "$SOURCE_APP" "$TEMP_APP"
      rm -rf "$TARGET_APP"
      mv "$TEMP_APP" "$TARGET_APP"
    else
      sudo rm -rf "$TEMP_APP"
      sudo ditto "$SOURCE_APP" "$TEMP_APP"
      sudo rm -rf "$TARGET_APP"
      sudo mv "$TEMP_APP" "$TARGET_APP"
    fi

    echo "SlovoKlad is installed at /Applications/Slovoklad.app"
    echo "You can now launch it from Applications, Finder, or Spotlight."
  BASH

  File.write(installer, script)
  FileUtils.chmod(0o755, installer)

  success("macOS installer created: #{installer}")
end

def select_linux_terminal
  return unless current_platform == 'linux'

  default_terminal = 'ghostty'
  print "Terminal command [#{default_terminal}]: "
  terminal = STDIN.gets.to_s.strip
  terminal = default_terminal if terminal.empty?

  unless terminal.match?(/\A[a-zA-Z0-9._+-]+\z/)
    error('Enter only the terminal executable name, without arguments or a path.')
    exit(1)
  end

  info("Linux terminal selected: #{terminal}")
  terminal
end

def create_linux_desktop_entry(terminal_command)
  return unless current_platform == 'linux'

  platform_dir = File.join(DIST_DIR, 'linux')
  executable = File.join(platform_dir, application_name)
  icon = File.join(platform_dir, 'Slovoklad.png')
  desktop_file = File.join(platform_dir, 'Slovoklad.desktop')

  unless File.file?(executable) && File.file?(icon)
    error('Linux executable or PNG icon is missing.')
    exit(1)
  end

  info('Creating Linux desktop entry...')

  escape_exec = lambda do |path|
    path.gsub(/[\\\"`$]/) { |char| "\\#{char}" }
  end

  desktop_entry = <<~DESKTOP
    [Desktop Entry]
    Version=1.0
    Type=Application
    Name=SlovoKlad
    Comment=SlovoKlad study application
    Exec=#{terminal_command} -e #{escape_exec.call(executable)}
    Path=#{platform_dir}
    Icon=#{icon}
    Terminal=false
    Categories=Education;
    StartupNotify=false
  DESKTOP

  File.write(desktop_file, desktop_entry)
  FileUtils.chmod(0o755, desktop_file)

  success("Linux desktop entry created: #{desktop_file}")
end

def create_linux_installer(terminal_command)
  return unless current_platform == 'linux'

  platform_dir = File.join(DIST_DIR, 'linux')
  installer = File.join(platform_dir, 'install.sh')

  script = <<~'BASH'
    #!/bin/bash
    set -e

    SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
    APP_DIR="$HOME/.local/share/slovoklad"
    APPLICATIONS_DIR="$HOME/.local/share/applications"

    mkdir -p "$APP_DIR" "$APPLICATIONS_DIR"

    cp "$SCRIPT_DIR/__APP_EXECUTABLE__" "$APP_DIR/__APP_EXECUTABLE__"
    cp "$SCRIPT_DIR/Slovoklad.png" "$APP_DIR/Slovoklad.png"
    chmod +x "$APP_DIR/__APP_EXECUTABLE__"

    escape_desktop_value() {
      local value="$1"
      value="${value//\\/\\\\}"
      value="${value//\"/\\\"}"
      value="${value//\`/\\\`}"
      value="${value//\$/\\\$}"
      printf '%s' "$value"
    }

    EXEC_PATH="$(escape_desktop_value "$APP_DIR/__APP_EXECUTABLE__")"
    APP_PATH="$(escape_desktop_value "$APP_DIR")"
    ICON_PATH="$(escape_desktop_value "$APP_DIR/Slovoklad.png")"
    TERMINAL_COMMAND="__TERMINAL_COMMAND__"

    cat > "$APPLICATIONS_DIR/Slovoklad.desktop" <<EOF
    [Desktop Entry]
    Version=1.0
    Type=Application
    Name=SlovoKlad
    Comment=SlovoKlad study application
    Exec=$TERMINAL_COMMAND -e $EXEC_PATH
    Path=$APP_PATH
    Icon=$ICON_PATH
    Terminal=false
    Categories=Education;
    StartupNotify=false
    EOF

    chmod +x "$APPLICATIONS_DIR/Slovoklad.desktop"

    echo "SlovoKlad has been installed in your application menu."
  BASH

  script = script.sub('__TERMINAL_COMMAND__', terminal_command)
  script = script.gsub('__APP_EXECUTABLE__', application_name)

  File.write(installer, script)
  FileUtils.chmod(0o755, installer)

  success("Linux installer created: #{installer}")
end

def ensure_icon_tools
  platform = current_platform

  unless image_magick_command
    error('ImageMagick is not installed.')
    puts 'Install ImageMagick: https://imagemagick.org/script/download.php'
    exit(1)
  end

  case platform
  when 'macos'
    ensure_command_installed(
      'iconutil',
      'Install or use the macOS Command Line Developer Tools.'
    )
  end

  success('All required icon tools are available.')
end

# ============================================================
# BUILD
# ============================================================

# ============================================================
# BUILD OVERVIEW
# ============================================================

def print_build_overview(name)
  platforms = {
    'macos' => 'macOS',
    'windows' => 'Windows',
    'linux' => 'Linux'
  }

  puts
  puts "#{CLR_BOLD}SLOVOKLAD BUILD OVERVIEW#{CLR_RESET}"
  puts

  platforms.each do |platform, label|
    extension = platform == 'windows' ? '.exe' : ''
    filename = "#{name}#{extension}"
    path = File.join(DIST_DIR, platform, filename)

    if File.file?(path)
      size_mb = File.size(path) / 1024.0 / 1024.0

      puts "#{CLR_GREEN}OK#{CLR_RESET}  #{label.ljust(8)} " \
           "#{filename} (#{format('%.1f', size_mb)} MB)"
    else
      puts "#{CLR_YELLOW}--#{CLR_RESET}  #{label.ljust(8)} Not built yet"
    end
  end

  puts
end

# Tebako 2.8.x assigns every pressed executable package version 0.0.0.
# Include a per-build nonce in the package name so even a repeat build of the
# same staged files cannot collide with older bytes in the runtime cache.
# The public executable filename remains unchanged.
def tebako_payload_id(directory)
  digest = Digest::SHA256.new
  digest.update(Time.now.utc.iso8601(9))
  Find.find(directory) do |path|
    next unless File.file?(path) && !File.symlink?(path)

    relative = path.delete_prefix("#{directory}#{File::SEPARATOR}").tr('\\\\', '/')
    digest.update(relative)
    digest.update("\\0")
    File.open(path, 'rb') do |file|
      buffer = +' '
      buffer.clear
      buffer.force_encoding(Encoding::BINARY)
      digest.update(buffer) while file.read(1024 * 1024, buffer)
    end
    digest.update("\\0")
  end
  digest.hexdigest[0, 12]
end


def build_executable(terminal_command = nil, ruby_version: nil)
  platform = current_platform
  name = application_name

  platform_dir = File.join(DIST_DIR, platform)
  FileUtils.mkdir_p(platform_dir)

  extension = platform == 'windows' ? '.exe' : ''
  output = File.join(platform_dir, "#{name}#{extension}")
  previous_output = File.join(platform_dir, "Slovoklad#{extension}")
  FileUtils.rm_f(previous_output) unless previous_output == output

  info("Building #{platform.upcase} executable...")

  # Tebako 2.8.x fixes the package version at 0.0.0. Its runtime cache
  # therefore needs a content-specific package name to avoid digest clashes
  # between different SlovoKlad builds. Rename the finished executable back
  # to the stable public filename after Tebako has embedded that identity.
  payload_id = tebako_payload_id(STAGING_DIR)
  # CI can deliberately recreate the pre-fix package identity to seed a legacy cache.
  package_name = ENV.fetch("SLOVOKLAD_TEBAKO_PACKAGE_NAME", "").strip
  package_name = "#{name}-#{payload_id}" if package_name.empty?
  package_extension = platform == 'windows' ? '.exe' : ''
  package_output = File.join(platform_dir, "#{package_name}#{package_extension}")
  FileUtils.rm_f(package_output)
  packager_output = platform == 'windows' ? File.join(platform_dir, package_name) : package_output

  # Gemfile marks this as a Ruby project; v2 resolves the engine from its
  # project metadata. Use fat mode so the runtime pair travels in the package.
  command = [
    'tebako', 'press',
    '-r', STAGING_DIR,
    '-e', ENTRY_POINT,
    '-o', packager_output,
    '-R', ruby_version,
    '-m', 'self-contained',
    '--tebako-version', DEFAULT_TEBAKO_RUNTIME_RELEASE
  ]

  # SlovoKlad ships as a standalone executable, not as a Tebako-managed
  # installed payload. --no-install prevents tebako install and lazy seeding
  # of carried artifacts into the shared machine cache.
  # The explicit override is used only by the Linux cache-collision fixture.
  command << '--no-install' unless ENV['SLOVOKLAD_ALLOW_LAZY_SEED'] == '1'


  puts command.join(' ')
  puts

  unless run_with_spinner("Building #{platform.upcase} self-contained executable", *command)
    error("Build failed for #{platform}.")
    exit(1)
  end

  unless File.file?(package_output)
    error('Tebako reported success but the content-versioned package is missing.')
    exit(1)
  end

  FileUtils.mv(package_output, output) unless File.expand_path(package_output) == File.expand_path(output)
  success("Executable created: #{output} (Tebako package identity: #{package_name}@0.0.0)")

  create_macos_app_bundle
  create_macos_installer
  create_linux_desktop_entry(terminal_command)
  create_linux_installer(terminal_command)

  if platform == 'windows'
    minimum_size = 20 * 1024 * 1024
    actual_size = File.size(output)
    if actual_size < minimum_size
      error("Windows executable is unexpectedly small (#{(actual_size / 1024.0 / 1024.0).round(1)} MB). Expected at least 20 MB for a self-contained package.")
      error('The Tebako runtime may not have been embedded. Refusing to distribute this executable.')
      exit(1)
    end
    success("Self-contained Windows package verified: #{(actual_size / 1024.0 / 1024.0).round(1)} MB")
  end

  history_file = File.join(DIST_DIR, 'build_history.log')

  File.open(history_file, 'a') do |file|
    file.puts [
      Time.now.iso8601,
      platform,
      RUBY_VERSION,
      File.basename(output),
      "#{(File.size(output) / 1024.0 / 1024.0).round(1)} MB"
    ].join(' | ')
  end

  print_build_overview(name)
end

# ============================================================
# MAIN
# ============================================================

begin
  Dir.chdir(ROOT_DIR)

  prepare_gem_executable_path
  ensure_tebako_installed
  # Set TEBAKO_SKIP_CLI_UPDATE=1 to keep the installed CLI fixed for reproducible
  # runtime comparisons. Normal builds continue checking the latest complete release.
  if ENV['TEBAKO_SKIP_CLI_UPDATE'] == '1'
    warning('Skipping automatic Tebako CLI update (TEBAKO_SKIP_CLI_UPDATE=1).')
  else
    install_latest_tebako_cli
  end
  ensure_icon_tools

  ruby_version = tebako_ruby_version
  configure_tebako_build_store(ruby_version)
  info("Tebako Ruby runtime version: #{ruby_version}")
  prepare_staging_directory
  prepare_icon_assets
  terminal_command = select_linux_terminal
  build_executable(terminal_command, ruby_version: ruby_version)

  puts
  success('Build completed successfully.')
ensure
  FileUtils.rm_rf(STAGING_DIR)
end
