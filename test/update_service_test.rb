require 'minitest/autorun'
require 'fileutils'
require 'minitest/mock'
require 'tmpdir'
require_relative '../models/update_service'

class UpdateServiceTest < Minitest::Test
  def test_accepts_https_origin_with_or_without_git_suffix
    assert UpdateService.valid_repository_url?('https://github.com/Ikuyu/SlovoKlad.git')
    assert UpdateService.valid_repository_url?('https://github.com/Ikuyu/SlovoKlad')
  end

  def test_accepts_ssh_origin_formats
    assert UpdateService.valid_repository_url?('git@github.com:Ikuyu/SlovoKlad.git')
    assert UpdateService.valid_repository_url?('ssh://git@github.com/Ikuyu/SlovoKlad.git')
  end

  def test_packaged_installation_delegates_to_packaged_updater
    packaged_result = PackagedUpdateService::Result.new(status: :current)
    packaged_updater = Object.new
    packaged_updater.define_singleton_method(:check) { packaged_result }

    PackagedUpdateService.stub(:new, packaged_updater) do
      service = UpdateService.new(executable: true)
      assert_equal :current, service.check.status
    end
  end

  def test_rejects_other_repositories
    refute UpdateService.valid_repository_url?('https://github.com/example/SlovoKlad.git')
    refute UpdateService.valid_repository_url?('https://github.com/Ikuyu/OtherProject.git')
  end

  def test_accepts_a_clean_main_source_clone
    with_source_repository do |directory|
      service = UpdateService.new(root: directory, executable: false)
      assert service.send(:validate_source_install!)
    end
  end

  def test_ignores_the_installer_marker_in_a_source_clone
    with_source_repository do |directory|
      File.write(File.join(directory, '.slovoklad-install-marker'), '')
      service = UpdateService.new(root: directory, executable: false)

      assert service.send(:validate_source_install!)
    end
  end

  def test_ignores_bundler_generated_files_in_a_source_clone
    with_source_repository do |directory|
      FileUtils.mkdir_p(File.join(directory, '.bundle'))
      FileUtils.mkdir_p(File.join(directory, 'vendor/bundle/ruby/4.0.0/bin'))
      File.write(File.join(directory, '.bundle/config'), 'BUNDLE_PATH: vendor/bundle')
      File.write(File.join(directory, '.slovoklad-installed-fonts'), "JetBrains Mono\n")
      File.write(File.join(directory, 'vendor/bundle/ruby/4.0.0/bin/bundle'), 'bundler executable')
      File.write(File.join(directory, 'Gemfile.lock'), "BUNDLED WITH\n   2.6.0\n")
      service = UpdateService.new(root: directory, executable: false)

      assert service.send(:validate_source_install!)
    end
  end

  def test_restores_bundler_generated_lockfile_before_source_update
    with_source_repository do |directory|
      File.write(File.join(directory, 'Gemfile.lock'), "BUNDLED WITH\n   2.6.0\n")
      service = UpdateService.new(root: directory, executable: false)

      service.send(:restore_generated_bundle_state!)

      assert_equal "BUNDLED WITH\n   2.5.0\n", File.read(File.join(directory, 'Gemfile.lock'))
      assert_equal '', git!(directory, 'status', '--porcelain', '--', 'Gemfile.lock').strip
    end
  end

  def test_installer_marker_does_not_hide_other_local_changes
    with_source_repository do |directory|
      File.write(File.join(directory, '.slovoklad-install-marker'), '')
      File.write(File.join(directory, 'local-change.txt'), 'local data')
      service = UpdateService.new(root: directory, executable: false)

      error = assert_raises(RuntimeError) { service.send(:validate_source_install!) }
      assert_equal UpdateService::SOURCE_UPDATE_LOCAL_CHANGES, error.message
    end
  end

  def test_ignores_all_installer_metadata_files_in_a_source_clone
    with_source_repository do |directory|
      %w[
        .slovoklad-install-marker
        .slovoklad-install-mode
        .slovoklad-data-dir
        .slovoklad-bin-dir
        .slovoklad-font-dir
        .slovoklad-app-dir
      ].each do |filename|
        File.write(File.join(directory, filename), 'installer metadata')
      end
      service = UpdateService.new(root: directory, executable: false)

      assert service.send(:validate_source_install!)
    end
  end

  def test_installer_metadata_does_not_hide_other_local_changes
    with_source_repository do |directory|
      File.write(File.join(directory, '.slovoklad-install-mode'), 'source')
      File.write(File.join(directory, 'local-change.txt'), 'local data')
      service = UpdateService.new(root: directory, executable: false)

      error = assert_raises(RuntimeError) { service.send(:validate_source_install!) }
      assert_equal UpdateService::SOURCE_UPDATE_LOCAL_CHANGES, error.message
    end
  end

  def test_blocks_source_updates_when_the_working_tree_is_dirty
    with_source_repository do |directory|
      File.write(File.join(directory, 'local-change.txt'), 'local data')
      service = UpdateService.new(root: directory, executable: false)

      error = assert_raises(RuntimeError) { service.send(:validate_source_install!) }
      assert_equal UpdateService::SOURCE_UPDATE_LOCAL_CHANGES, error.message
      assert_equal UpdateService::SOURCE_UPDATE_LOCAL_CHANGES, service.check.error
    end
  end

  def test_test_override_allows_only_app_info_yml_to_be_modified
    with_source_repository do |directory|
      File.write(File.join(directory, 'app_info.yml'), "app_version: 0.14.3\n")
      service = UpdateService.new(root: directory, executable: false)

      with_app_info_test_override do
        assert service.send(:validate_source_install!)
      end
    end
  end

  def test_test_override_still_blocks_other_local_changes
    with_source_repository do |directory|
      File.write(File.join(directory, 'app_info.yml'), "app_version: 0.14.3\n")
      File.write(File.join(directory, 'local-change.txt'), 'local data')
      service = UpdateService.new(root: directory, executable: false)

      with_app_info_test_override do
        error = assert_raises(RuntimeError) { service.send(:validate_source_install!) }
        assert_equal UpdateService::SOURCE_UPDATE_LOCAL_CHANGES, error.message
      end
    end
  end

  def test_test_override_restores_app_info_yml_before_update
    with_source_repository do |directory|
      original = File.read(File.join(directory, 'app_info.yml'))
      File.write(File.join(directory, 'app_info.yml'), "app_version: 0.14.3\n")
      service = UpdateService.new(root: directory, executable: false)

      with_app_info_test_override do
        service.send(:restore_app_info_for_test!)
      end

      assert_equal original, File.read(File.join(directory, 'app_info.yml'))
      assert_equal '', git!(directory, 'status', '--porcelain', '--', 'app_info.yml').strip
    end
  end

  def test_blocks_source_updates_on_a_non_main_branch
    with_source_repository do |directory|
      git!(directory, 'checkout', '-b', 'feature/local')
      service = UpdateService.new(root: directory, executable: false)

      error = assert_raises(RuntimeError) { service.send(:validate_source_install!) }
      assert_includes error.message, 'main branch'
    end
  end

  private

  def with_app_info_test_override
    previous = ENV['SLOVOKLAD_IGNORE_APP_INFO']
    ENV['SLOVOKLAD_IGNORE_APP_INFO'] = '1'
    yield
  ensure
    previous.nil? ? ENV.delete('SLOVOKLAD_IGNORE_APP_INFO') : ENV['SLOVOKLAD_IGNORE_APP_INFO'] = previous
  end

  def with_source_repository
    Dir.mktmpdir('slovoklad-update-test-') do |directory|
      git!(directory, 'init')
      git!(directory, 'checkout', '-b', 'main')
      git!(directory, 'config', 'user.name', 'SlovoKlad tests')
      git!(directory, 'config', 'user.email', 'tests@example.invalid')
      File.write(File.join(directory, 'app_info.yml'), "app_version: 0.14.4\n")
      File.write(File.join(directory, 'Gemfile.lock'), "BUNDLED WITH\n   2.5.0\n")
      git!(directory, 'add', 'app_info.yml', 'Gemfile.lock')
      git!(directory, 'commit', '-m', 'Initial test commit')
      git!(directory, 'remote', 'add', 'origin', 'https://github.com/Ikuyu/SlovoKlad.git')
      yield directory
    end
  end

  def git!(directory, *arguments)
    output, status = Open3.capture2e('git', '-C', directory, *arguments)
    raise output unless status.success?

    output
  end

end
