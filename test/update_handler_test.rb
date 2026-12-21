require 'minitest/autorun'
require_relative '../controllers/concerns/update_handler'

class UpdateHandlerTest < Minitest::Test
  def setup
    @handler = Object.new.extend(UpdateHandler)
  end

  def test_update_prompt_version_includes_source_commit_count
    result = UpdateService::Result.new(status: :available, version: '0.14.6', behind: 2)

    assert_equal 'v0.14.6 (2 commits)', @handler.send(:update_prompt_version, result)
  end

  def test_update_prompt_version_supports_packaged_results_without_commit_count
    result = PackagedUpdateService::Result.new(status: :available, version: '0.14.6')

    assert_equal 'v0.14.6', @handler.send(:update_prompt_version, result)
  end
end
