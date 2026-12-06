# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'shellwords'

module Tts
  class PiperInstaller
    PACKAGE_NAME = 'piper-tts>=1.9.0,<2'
    DEFAULT_VOICE = 'ru_RU-irina-medium'
    DEFAULT_LANGUAGE = 'ru_RU'

    def initialize(python: nil, voice: nil)
      @requested_python = python
      @requested_voice = voice
    end

    def install
      root = EngineRegistry.engine_root('piper')
      entry = EngineRegistry::ENGINES.find { |item| item.id == 'piper' }
      raise "Piper is already installed at #{root}" if EngineRegistry.installed?(entry)

      source_worker = File.expand_path('../piper_tts_worker.py', __dir__)
      raise "Piper worker not found: #{source_worker}" unless File.file?(source_worker)

      python_command = find_python
      FileUtils.mkdir_p(root)
      venv_dir = File.join(root, 'venv')
      run!(*python_command, '-m', 'venv', venv_dir)
      python = venv_python(venv_dir)
      run!(python, '-m', 'pip', 'install', '--upgrade', 'pip')
      run!(python, '-m', 'pip', 'install', PACKAGE_NAME)

      voices_dir = File.join(root, 'voices')
      FileUtils.mkdir_p(voices_dir)
      selected_voice = choose_voice(python, voices_dir)
      download_voice!(python, voices_dir, selected_voice)
      FileUtils.cp(source_worker, File.join(root, 'piper_tts_worker.py'))

      EngineRegistry.update_configuration('piper',
        'engine' => 'piper',
        'package' => 'piper-tts',
        'voice' => selected_voice,
        'language' => selected_voice.split('-', 2).first
      )

      puts
      puts "Piper installed in: #{root}"
      puts "Default voice: #{selected_voice}"
      puts 'Use: ruby bin/slovoklad-tts command piper'
      0
    rescue StandardError
      FileUtils.rm_rf(root) if root && File.directory?(root) && !EngineRegistry.installed?(EngineRegistry::ENGINES.find { |item| item.id == 'piper' })
      raise
    end

    def self.available_voices(python, language = DEFAULT_LANGUAGE)
      output, error, status = Open3.capture3(python, '-m', 'piper_tts.download_voices')
      raise "Could not retrieve Piper voice catalogue: #{error.strip}" unless status.success?

      output.lines.map(&:strip).reject(&:empty?).select do |voice|
        language.nil? || language.empty? || voice.start_with?("#{language}-")
      end.sort
    end

    def self.installed_voices
      root = EngineRegistry.engine_root('piper')
      Dir.glob(File.join(root, 'voices', '*.onnx')).map { |path| File.basename(path, '.onnx') }.sort
    end

    def self.download_voice(python, voices_dir, voice)
      output, error, status = Open3.capture3(
        python, '-m', 'piper_tts.download_voices',
        '--download-dir', voices_dir, voice
      )
      raise "Could not download Piper voice #{voice}: #{[output, error].join("\n").strip}" unless status.success?

      model = File.join(voices_dir, "#{voice}.onnx")
      config = "#{model}.json"
      raise "Piper did not create the expected voice files for #{voice}." unless File.file?(model) && File.file?(config)

      model
    end

    private

    def choose_voice(python, voices_dir)
      voices = self.class.available_voices(python, DEFAULT_LANGUAGE)
      raise "No Piper voices found for language #{DEFAULT_LANGUAGE}." if voices.empty?

      if @requested_voice
        raise "Unknown Piper voice: #{@requested_voice}. Run 'ruby bin/slovoklad-tts voices piper' to list Russian voices." unless voices.include?(@requested_voice)
        return @requested_voice
      end

      puts
      puts "Available Piper #{DEFAULT_LANGUAGE} voices:"
      voices.each { |voice| puts "  #{voice}#{' (default)' if voice == DEFAULT_VOICE}" }
      return DEFAULT_VOICE if ! $stdin.tty? && voices.include?(DEFAULT_VOICE)
      return voices.first unless $stdin.tty?

      print "Choose a voice [#{DEFAULT_VOICE}]: "
      answer = $stdin.gets.to_s.strip
      selected = answer.empty? ? DEFAULT_VOICE : answer
      raise "Unknown Piper voice: #{selected}" unless voices.include?(selected)

      selected
    end

    def download_voice!(python, voices_dir, voice)
      puts "Downloading Piper voice #{voice}..."
      self.class.download_voice(python, voices_dir, voice)
    end

    def find_python
      candidates = if @requested_python && !@requested_python.empty?
                     [[@requested_python]]
                   elsif Gem.win_platform?
                     [['py', '-3'], ['python'], ['python3']]
                   else
                     [['python3'], ['python']]
                   end

      candidates.each do |candidate|
        begin
          version, _err, status = Open3.capture3(*candidate, '--version')
          return candidate if status.success? && version.start_with?('Python 3.')
        rescue Errno::ENOENT
          next
        end
      end

      raise 'Python 3 was not found. Install Python 3 and retry, or pass --python PATH.'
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
