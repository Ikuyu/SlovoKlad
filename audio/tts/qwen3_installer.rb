# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'shellwords'

module Tts
  class Qwen3Installer
    MODEL_ID = 'Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice'
    PACKAGE_NAMES = %w[qwen-tts soundfile].freeze
    MODEL_INFO = <<~PYTHON.freeze
      import json
      from qwen_tts import Qwen3TTSModel
      model = Qwen3TTSModel.from_pretrained("#{MODEL_ID}")
      print(json.dumps({
          "languages": list(model.model.get_supported_languages()),
          "speakers": list(model.model.get_supported_speakers()),
      }))
    PYTHON

    def initialize(python: nil, language: nil, speaker: nil)
      @requested_python = python
      @requested_language = language
      @requested_speaker = speaker
    end

    def install
      root = EngineRegistry.engine_root('qwen3')
      entry = EngineRegistry::ENGINES.find { |item| item.id == 'qwen3' }
      raise "Qwen3-TTS is already installed at #{root}" if EngineRegistry.installed?(entry)

      source_worker = File.expand_path('../qwen3_tts_worker.py', __dir__)
      raise "Qwen3-TTS worker not found: #{source_worker}" unless File.file?(source_worker)

      python_command = find_python
      FileUtils.mkdir_p(root)
      venv_dir = File.join(root, 'venv')
      run!(*python_command, '-m', 'venv', venv_dir)
      python = venv_python(venv_dir)
      run!(python, '-m', 'pip', 'install', '--upgrade', 'pip')
      run!(python, '-m', 'pip', 'install', *PACKAGE_NAMES)

      puts 'Downloading the Qwen3-TTS 0.6B model and checking supported languages and speakers...'
      info = load_model_info(python, root)
      language = choose_value('language', info.fetch('languages'), @requested_language)
      speaker = choose_value('speaker', info.fetch('speakers'), @requested_speaker)

      FileUtils.cp(source_worker, File.join(root, 'qwen3_tts_worker.py'))
      EngineRegistry.update_configuration('qwen3',
        'engine' => 'qwen3',
        'model' => MODEL_ID,
        'language' => language,
        'speaker' => speaker,
        'languages' => info.fetch('languages'),
        'speakers' => info.fetch('speakers')
      )

      puts
      puts "Qwen3-TTS installed in: #{root}"
      puts "Language: #{language}"
      puts "Default speaker: #{speaker}"
      puts 'Use: ruby bin/slovoklad-tts command qwen3'
      0
    rescue StandardError
      FileUtils.rm_rf(root) if root && File.directory?(root) && !EngineRegistry.installed?(EngineRegistry::ENGINES.find { |item| item.id == 'qwen3' })
      raise
    end

    private

    def load_model_info(python, root)
      env = { 'HF_HOME' => File.join(root, 'huggingface') }
      output, error, status = Open3.capture3(env, python, '-c', MODEL_INFO)
      raise "Could not load Qwen3-TTS model: #{[output, error].join("\n").strip}" unless status.success?

      json_line = output.lines.reverse.find do |line|
        begin
          parsed = JSON.parse(line)
          parsed.key?('languages') && parsed.key?('speakers')
        rescue JSON::ParserError
          false
        end
      end
      raise 'Qwen3-TTS did not return its supported languages and speakers.' unless json_line

      JSON.parse(json_line)
    end

    def choose_value(label, values, requested)
      values = Array(values).map(&:to_s).sort
      raise "Qwen3-TTS returned no supported #{label}s." if values.empty?
      if requested
        raise "Unsupported Qwen3-TTS #{label}: #{requested}. Available: #{values.join(', ')}" unless values.include?(requested)
        return requested
      end
      unless $stdin.tty?
        raise "Specify --#{label} for non-interactive installation. Available: #{values.join(', ')}."
      end

      puts
      puts "Available Qwen3-TTS #{label}s:"
      values.each { |value| puts "  #{value}" }
      print "Choose #{label}: "
      selected = $stdin.gets.to_s.strip
      raise "A Qwen3-TTS #{label} is required." if selected.empty?
      raise "Unsupported Qwen3-TTS #{label}: #{selected}" unless values.include?(selected)

      selected
    end

    def find_python
      candidates = if @requested_python && !@requested_python.empty?
                     [[@requested_python]]
                   elsif Gem.win_platform?
                     [['py', '-3.12'], ['python3.12'], ['python']]
                   else
                     [['python3.12'], ['python3'], ['python']]
                   end

      candidates.each do |candidate|
        begin
          version, _err, status = Open3.capture3(*candidate, '--version')
          return candidate if status.success? && version.match?(/Python 3\.12\./)
        rescue Errno::ENOENT
          next
        end
      end

      raise 'Python 3.12 was not found. Qwen3-TTS recommends Python 3.12; pass --python PATH to select it.'
    end

    def venv_python(venv_dir)
      path = if Gem.win_platform?
               File.join(venv_dir, 'Scripts', 'python.exe')
             else
               File.join(venv_dir, 'bin', 'python')
             end
      raise "Python virtual environment was not created: #{path}" unless File.file?(path)

      path
    end

    def run!(*command)
      puts "+ #{command.map { |part| Shellwords.escape(part) }.join(' ')}"
      success = system(*command)
      raise "Command failed (exit status #{$?&.exitstatus || 'unknown'})." unless success
    end
  end
end
