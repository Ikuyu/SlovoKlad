# frozen_string_literal: true

require 'minitest/autorun'

class TtsDependencyPinsTest < Minitest::Test
  ROOT = File.expand_path('..', __dir__)

  def test_piper_release_is_pinned
    source = File.read(File.join(ROOT, 'audio', 'tts', 'piper_installer.rb'))

    assert_includes source, "PACKAGE_NAME = 'piper-tts==1.9.0'"
  end

  def test_kokoro_and_direct_runtime_dependencies_are_pinned
    source = File.read(File.join(ROOT, 'audio', 'tts', 'kokoro_installer.rb'))

    assert_includes source, "'kokoro==0.9.4'"
    assert_includes source, "'soundfile==0.14.0'"
    assert_includes source, "'misaki[ja]==0.9.4'"
    assert_includes source, "'misaki[zh]==0.9.4'"
  end
end
