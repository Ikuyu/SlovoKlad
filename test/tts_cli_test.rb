# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'stringio'
require 'tmpdir'
require 'fileutils'
load File.expand_path('../bin/slovoklad-tts', __dir__)

class TtsCliTest < Minitest::Test
  def with_stdin(input)
    original = $stdin
    $stdin = StringIO.new(input)
    yield
  ensure
    $stdin = original
  end

  def test_yes_no_prompt_repeats_after_invalid_answer
    with_stdin("maybe\nyes\n") do
      output, = capture_io do
        assert SlovoKladTts.prompt_yes_no('Continue?', default: false)
      end
      assert_includes output, 'Please enter y or n'
    end
  end

  def test_yes_no_prompt_uses_default_for_empty_input
    with_stdin("\n") do
      output, = capture_io do
        refute SlovoKladTts.prompt_yes_no('Remove?', default: false)
      end
      assert_includes output, '[y/N]'
    end
  end

  def test_yes_no_prompt_returns_default_on_end_of_file
    with_stdin('') do
      assert SlovoKladTts.prompt_yes_no('Continue?', default: true)
    end
  end

  def test_yes_no_prompt_accepts_no
    with_stdin("no\n") do
      refute SlovoKladTts.prompt_yes_no('Remove?', default: true)
    end
  end

  def test_windows_python_path_uses_scripts_directory
    Dir.mktmpdir('slovoklad-tts-cli') do |root|
      expected = File.join(root, 'venv', 'Scripts', 'python.exe')
      FileUtils.mkdir_p(File.dirname(expected))
      File.write(expected, '')

      Tts::EngineRegistry.stub(:engine_root, root) do
        Gem.stub(:win_platform?, true) do
          assert_equal expected, SlovoKladTts.engine_python_path('piper')
        end
      end
    end
  end

  def test_unix_python_path_uses_bin_directory
    Dir.mktmpdir('slovoklad-tts-cli') do |root|
      expected = File.join(root, 'venv', 'bin', 'python')
      FileUtils.mkdir_p(File.dirname(expected))
      File.write(expected, '')

      Tts::EngineRegistry.stub(:engine_root, root) do
        Gem.stub(:win_platform?, false) do
          assert_equal expected, SlovoKladTts.engine_python_path('silero')
        end
      end
    end
  end

  def test_python_path_reports_missing_interpreter
    Dir.mktmpdir('slovoklad-tts-cli') do |root|
      Tts::EngineRegistry.stub(:engine_root, root) do
        Gem.stub(:win_platform?, false) do
          error = assert_raises(RuntimeError) { SlovoKladTts.engine_python_path('kokoro') }
          assert_match(/Managed Python interpreter not found/, error.message)
        end
      end
    end
  end
  def test_piper_command_preserves_paths_containing_spaces
    Dir.mktmpdir('slovoklad tts cli') do |root|
      python_dir = Gem.win_platform? ? 'Scripts' : 'bin'
      python_name = Gem.win_platform? ? 'python.exe' : 'python'
      python = File.join(root, 'venv', python_dir, python_name)
      worker = File.join(root, 'piper_tts_worker.py')
      model = File.join(root, 'voices', 'en_US-lessac-medium.onnx')
      [python, worker, model].each do |path|
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, '')
      end

      Tts::EngineRegistry.stub(:engine_root, root) do
        Tts::EngineRegistry.stub(:installed?, true) do
          Tts::EngineRegistry.stub(:configuration, { 'voice' => 'en_US-lessac-medium' }) do
            output, = capture_io { assert_equal 0, SlovoKladTts.show_engine_command(['piper']) }
            command = output.strip.delete_prefix('persistent:')
            assert_equal [python, worker, model], Shellwords.split(command)
          end
        end
      end
    end
  end

end
