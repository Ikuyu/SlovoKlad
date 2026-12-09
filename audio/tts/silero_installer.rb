# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'shellwords'

module Tts
  class SileroInstaller
    PACKAGE_NAMES = %w[torch soundfile omegaconf].freeze
    VOICES = %w[aidar baya kseniya xenia eugene].freeze
    DEFAULT_VOICE = 'xenia'
    # Use a fixed upstream Hub commit instead of following the mutable master branch.
    SILERO_MODELS_REF = 'e382298387332f2bf461fe6eadfde99104611b0c'.freeze
    MODEL_WARMUP = <<~PYTHON.freeze
      import torch
      model, _ = torch.hub.load(
          repo_or_dir="snakers4/silero-models:#{SILERO_MODELS_REF}",
          model="silero_tts",
          language="ru",
          speaker="v5_6_ru",
          trust_repo=True,
      )
      model.to(torch.device("cpu"))
      print("Silero Russian model is ready.")
    PYTHON

    def self.available_voices
      VOICES
    end

    def self.default_voice
      DEFAULT_VOICE
    end

    def self.cached_model_paths
      torch_hub_dirs = []
      torch_home = ENV['TORCH_HOME'].to_s
      xdg_cache = ENV['XDG_CACHE_HOME'].to_s

      torch_hub_dirs << File.join(torch_home, 'hub') unless torch_home.empty?
      torch_hub_dirs << File.join(xdg_cache, 'torch', 'hub') unless xdg_cache.empty?
      torch_hub_dirs << File.join(Dir.home, '.cache', 'torch', 'hub')

      torch_hub_dirs.uniq.flat_map do |hub_dir|
        next [] unless File.directory?(hub_dir)

        repo_dirs = Dir.glob(File.join(hub_dir, 'snakers4_silero-models_*'))
        checkpoints = File.join(hub_dir, 'checkpoints')
        model_files = File.directory?(checkpoints) ? Dir.glob(File.join(checkpoints, 'v5_6_ru.pt')) : []
        repo_dirs + model_files
      end.uniq
    end

    def initialize(python: nil, voice: nil)
      @requested_python = python
      @requested_voice = voice
    end

    def install
      created = false
      root = EngineRegistry.engine_root('silero')
      raise "Silero is already installed at #{root}" if EngineRegistry.installed?(EngineRegistry::ENGINES.find { |item| item.id == 'silero' })

      selected_voice = choose_voice
      source_worker = File.expand_path('../silero_tts_worker.py', __dir__)
      raise "Silero worker not found: #{source_worker}" unless File.file?(source_worker)
      source_protocol = File.expand_path('../tts_worker_protocol.py', __dir__)
      raise "TTS worker protocol not found: #{source_protocol}" unless File.file?(source_protocol)

      python_command = find_python
      FileUtils.mkdir_p(root)
      created = true
      venv_dir = File.join(root, 'venv')
      run!(*python_command, '-m', 'venv', venv_dir)

      python = venv_python(venv_dir)
      run!(python, '-m', 'pip', 'install', *PACKAGE_NAMES)
      FileUtils.cp(source_worker, File.join(root, 'silero_tts_worker.py'))
      FileUtils.cp(source_protocol, File.join(root, 'tts_worker_protocol.py'))

      puts 'Downloading and checking the Silero Russian model...'
      run!(python, '-c', MODEL_WARMUP)

      EngineRegistry.update_configuration('silero',
        'engine' => 'silero',
        'model' => 'v5_6_ru',
        'voice' => selected_voice,
        'language' => 'ru'
      )

      puts
      puts "Silero installed in: #{root}"
      puts "Default voice: #{selected_voice} (Russian)"
      puts 'Use the command shown by: ruby bin/slovoklad-tts command silero'
      0
    rescue StandardError
      FileUtils.rm_rf(root) if created && root && File.directory?(root)
      raise
    end

    private

    def choose_voice
      if @requested_voice
        unless VOICES.include?(@requested_voice)
          raise ArgumentError, "Unknown Silero voice: #{@requested_voice}. Available voices: #{VOICES.join(', ')}"
        end
        return @requested_voice
      end

      puts
      puts 'Available Silero Russian voices:'
      VOICES.each { |voice| puts "  #{voice}#{' (default)' if voice == DEFAULT_VOICE}" }

      return DEFAULT_VOICE unless $stdin.tty?

      print "Choose a voice [#{DEFAULT_VOICE}]: "
      answer = $stdin.gets
      raise 'Input cancelled while choosing a Silero voice.' unless answer

      selected = answer.strip
      selected = DEFAULT_VOICE if selected.empty?
      loop do
        return DEFAULT_VOICE if selected.empty?
        return selected if VOICES.include?(selected)

        puts "Unknown Silero voice: #{selected}. Available voices: #{VOICES.join(', ')}."
        print "Choose a voice [#{DEFAULT_VOICE}]: "
        answer = $stdin.gets
        raise 'Input cancelled while choosing a Silero voice.' unless answer

        selected = answer.strip
      end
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
