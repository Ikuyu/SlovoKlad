require 'minitest/autorun'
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

  def test_blocks_source_updates_when_the_working_tree_is_dirty
    with_source_repository do |directory|
      File.write(File.join(directory, 'local-change.txt'), 'local data')
      service = UpdateService.new(root: directory, executable: false)

      error = assert_raises(RuntimeError) { service.send(:validate_source_install!) }
      assert_equal UpdateService::SOURCE_UPDATE_LOCAL_CHANGES, error.message
      assert_equal UpdateService::SOURCE_UPDATE_LOCAL_CHANGES, service.check.error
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

  def with_source_repository
    Dir.mktmpdir('slovoklad-update-test-') do |directory|
      git!(directory, 'init')
      git!(directory, 'checkout', '-b', 'main')
      git!(directory, 'config', 'user.name', 'SlovoKlad tests')
      git!(directory, 'config', 'user.email', 'tests@example.invalid')
      File.write(File.join(directory, 'app_info.yml'), "app_version: 0.14.4\n")
      git!(directory, 'add', 'app_info.yml')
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
