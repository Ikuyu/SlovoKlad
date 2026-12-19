require 'minitest/autorun'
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

  def test_packaged_installation_reports_unconfigured_update_source
    service = UpdateService.new(executable: true)
    assert_equal :not_configured, service.check.status
  end

  def test_rejects_other_repositories
    refute UpdateService.valid_repository_url?('https://github.com/example/SlovoKlad.git')
    refute UpdateService.valid_repository_url?('https://github.com/Ikuyu/OtherProject.git')
  end
end
