require 'open3'
require 'rbconfig'
require 'timeout'
require 'yaml'
require_relative 'packaged_update_service'

class UpdateService
  APP_ROOT = if Object.const_defined?(:APP_ROOT)
                ::APP_ROOT
              else
                begin
                  File.realpath(File.expand_path('..', __dir__))
                rescue SystemCallError
                  File.expand_path('..', __dir__)
                end
              end.freeze
  REPOSITORY_URL = 'https://github.com/Ikuyu/SlovoKlad'.freeze
  SOURCE_UPDATE_LOCAL_CHANGES = 'source_install_local_changes'.freeze
  UPDATE_TIMEOUT = 30
  BUNDLE_TIMEOUT = 300

  Result = Struct.new(:status, :version, :behind, :error, keyword_init: true)

  def initialize(root: APP_ROOT, executable: packaged_executable?)
    @root = executable ? root.to_s : File.realpath(root)
    @executable = executable
  end

  def check
    return PackagedUpdateService.new.check if @executable

    validate_source_install!
    git!('fetch', '--quiet', 'origin', 'main')
    ahead = git!('rev-list', '--count', 'origin/main..HEAD').strip.to_i
    raise 'Local commits are not present on origin/main; automatic updates are blocked.' if ahead.positive?
    behind = git!('rev-list', '--count', 'HEAD..origin/main').strip.to_i
    return Result.new(status: :current, behind: 0) if behind.zero?

    metadata = YAML.safe_load(git!('show', 'origin/main:app_info.yml'), permitted_classes: [], aliases: false) || {}
    version = metadata.fetch('app_version').to_s
    Result.new(status: :available, version: version, behind: behind)
  rescue StandardError => e
    Result.new(status: :error, error: e.message)
  end

  def update!
    return PackagedUpdateService.new.update! if @executable

    validate_source_install!
    restore_app_info_for_test! if ignore_app_info_for_test?
    git!('fetch', '--quiet', 'origin', 'main')
    ahead = git!('rev-list', '--count', 'origin/main..HEAD').strip.to_i
    raise 'Local commits are not present on origin/main; automatic updates are blocked.' if ahead.positive?
    behind = git!('rev-list', '--count', 'HEAD..origin/main').strip.to_i
    return Result.new(status: :current, behind: 0) if behind.zero?

    previous_commit = git!('rev-parse', 'HEAD').strip
    changed_files = git!('diff', '--name-only', 'HEAD..origin/main').lines.map(&:strip)
    restore_generated_bundle_state!
    git!('pull', '--ff-only', 'origin', 'main')

    install_updated_dependencies!(previous_commit) if (changed_files & %w[Gemfile Gemfile.lock]).any?

    metadata = YAML.safe_load(git!('show', 'HEAD:app_info.yml'), permitted_classes: [], aliases: false) || {}
    Result.new(status: :updated, version: metadata['app_version'].to_s, behind: behind)
  rescue StandardError => e
    Result.new(status: :error, error: e.message)
  end

  def self.valid_repository_url?(url)
    normalized = url.to_s.strip.sub(/\.git\z/i, '').downcase
    normalized == REPOSITORY_URL.downcase ||
      normalized == 'git@github.com:ikuyu/slovoklad' ||
      normalized == 'ssh://git@github.com/ikuyu/slovoklad'
  end

  private

  def packaged_executable?
    File.file?(File.join(APP_ROOT, 'slovoklad-packaged-build.flag')) ||
      File.basename($PROGRAM_NAME.to_s).casecmp('stub.rb').zero? ||
      ENV['TEBAKO'].to_s == '1'
  end

  def ignore_app_info_for_test?
    ENV['SLOVOKLAD_IGNORE_APP_INFO'] == '1'
  end

  # The explicit test override discards only the local app_info.yml edit before pulling.
  def restore_app_info_for_test!
    git!('restore', '--source=HEAD', '--staged', '--worktree', '--', 'app_info.yml')
  end

  def validate_source_install!
    git_directory = File.join(@root, '.git')
    raise 'This installation is not a Git clone; automatic source updates are unavailable.' unless File.exist?(git_directory)

    top_level = git!('rev-parse', '--show-toplevel').strip
    raise 'The application directory does not match the Git repository root.' unless File.realpath(top_level) == @root

    branch = git!('branch', '--show-current').strip
    raise "Updates are only supported on the main branch (current branch: #{branch})." unless branch == 'main'

    remote = git!('remote', 'get-url', 'origin').strip
    raise 'The origin remote is not the SlovoKlad GitHub repository.' unless self.class.valid_repository_url?(remote)

    installer_metadata = %w[
      .slovoklad-install-marker
      .slovoklad-install-mode
      .slovoklad-data-dir
      .slovoklad-bin-dir
      .slovoklad-font-dir
      .slovoklad-app-dir
      .slovoklad-installed-fonts
    ]
    dirty = git!('status', '--porcelain', '--untracked-files=all').lines
    dirty.reject! do |line|
      path = line[3..].to_s.strip
      installer_metadata.include?(path) ||
        path == '.bundle/config' ||
        path == 'Gemfile.lock' ||
        path.start_with?('vendor/bundle/') ||
        (ignore_app_info_for_test? && path == 'app_info.yml')
    end
    raise SOURCE_UPDATE_LOCAL_CHANGES unless dirty.empty?

    true
  end

  # Bundler may rewrite the lockfile locally; restore the repository copy before fast-forwarding.
  def restore_generated_bundle_state!
    git!('restore', '--source=HEAD', '--staged', '--worktree', '--', 'Gemfile.lock')
  end

  def install_updated_dependencies!(previous_commit)
    output, status = run_command('bundle', 'install', timeout: BUNDLE_TIMEOUT)
    raise output.to_s.strip unless status.success?
  rescue StandardError => e
    git!('reset', '--hard', previous_commit)
    raise "Bundler could not install the updated dependencies; the source update was rolled back: #{e.message}"
  end

  def git!(*arguments)
    output, status = run_command('git', '-C', @root, *arguments)
    raise output.to_s.strip.empty? ? "Git command failed: #{arguments.join(' ')}" : output.to_s.strip unless status.success?

    output
  end

  def run_command(*arguments, timeout: UPDATE_TIMEOUT)
    Timeout.timeout(timeout) do
      Open3.capture2e(*arguments, chdir: @root)
    end
  end
end
