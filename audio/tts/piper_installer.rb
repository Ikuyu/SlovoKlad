# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'shellwords'

module Tts
  class PiperInstaller
    PACKAGE_NAME = 'piper-tts>=1.9.0,<2'
    DEFAULT_VOICE_BY_LANGUAGE = {
      'en_US' => 'en_US-lessac-medium',
      'ru_RU' => 'ru_RU-irina-medium'
    }.freeze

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
      source_protocol = File.expand_path('../tts_worker_protocol.py', __dir__)
      raise "TTS worker protocol not found: #{source_protocol}" unless File.file?(source_protocol)

      python_command = find_python
      FileUtils.mkdir_p(root)
      venv_dir = File.join(root, 'venv')
      run!(*python_command, '-m', 'venv', venv_dir)
      python = venv_python(venv_dir)
      run!(python, '-m', 'pip', 'install', '--upgrade', 'pip')
      run!(python, '-m', 'pip', 'install', PACKAGE_NAME)

      voices_dir = File.join(root, 'voices')
      FileUtils.mkdir_p(voices_dir)
      selected_voice = choose_voice(python)
      download_voice!(python, voices_dir, selected_voice)
      FileUtils.cp(source_worker, File.join(root, 'piper_tts_worker.py'))
      FileUtils.cp(source_protocol, File.join(root, 'tts_worker_protocol.py'))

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

    def self.available_voices(python, language = nil)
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

    def choose_voice(python)
      voices = self.class.available_voices(python)
      raise 'No Piper voices were found in the online catalogue.' if voices.empty?

      if @requested_voice
        raise "Unknown Piper voice: #{@requested_voice}. Run 'ruby bin/slovoklad-tts available piper' to list voices." unless voices.include?(@requested_voice)
        return @requested_voice
      end

      languages = voices.map { |voice| voice.split('-', 2).first }.uniq.sort
      unless $stdin.tty?
        raise "Choose a Piper voice explicitly with --voice. Available languages: #{languages.join(', ')}."
      end

      puts
      puts 'Available Piper languages:'
      languages.each { |language| puts "  #{language}" }
      loop do
        print 'Choose language code: '
        answer = $stdin.gets
        raise 'Input cancelled while choosing a Piper language.' unless answer

        language = answer.strip
        break if languages.include?(language)

        puts "Unknown language code: #{language.empty? ? '(empty)' : language}. Available languages: #{languages.join(', ')}."
      end

      language_voices = voices.select { |voice| voice.start_with?("#{language}-") }
      default_voice = DEFAULT_VOICE_BY_LANGUAGE[language]
      default_voice = language_voices.first unless language_voices.include?(default_voice)

      puts
      puts "Available Piper voices for #{language}:"
      language_voices.each { |voice| puts "  #{voice}#{' (default)' if voice == default_voice}" }
      loop do
        print "Choose voice [#{default_voice}]: "
        answer = $stdin.gets
        raise 'Input cancelled while choosing a Piper voice.' unless answer

        selected = answer.strip
        selected = default_voice if selected.empty?
        return selected if language_voices.include?(selected)

        puts "Unknown voice for #{language}: #{selected}. Choose one of: #{language_voices.join(', ')}."
      end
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
