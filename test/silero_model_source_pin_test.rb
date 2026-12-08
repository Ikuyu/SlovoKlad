# frozen_string_literal: true

require 'minitest/autorun'

class SileroModelSourcePinTest < Minitest::Test
  EXPECTED_REF = 'e382298387332f2bf461fe6eadfde99104611b0c'

  def test_installer_uses_the_pinned_upstream_commit
    source = File.read(File.expand_path('../audio/tts/silero_installer.rb', __dir__))

    assert_includes source, "SILERO_MODELS_REF = '#{EXPECTED_REF}'"
    assert_includes source, 'snakers4/silero-models:#{SILERO_MODELS_REF}'
    refute_includes source, 'repo_or_dir="snakers4/silero-models"'
  end

  def test_worker_uses_the_same_pinned_upstream_commit
    source = File.read(File.expand_path('../audio/silero_tts_worker.py', __dir__))

    assert_includes source, "MODEL_REPO = \"snakers4/silero-models:#{EXPECTED_REF}\""
    refute_includes source, 'repo_or_dir="snakers4/silero-models"'
  end
end
