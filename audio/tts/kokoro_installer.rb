# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'shellwords'

module Tts
  class KokoroInstaller
    PACKAGE_NAMES = ['kokoro==0.9.4', 'soundfile==0.14.0', 'misaki[ja]==0.9.4', 'misaki[zh]==0.9.4'].freeze
    LANGUAGES = {
      'a' => 'American English',
      'b' => 'British English',
      'e' => 'Spanish',
      'f' => 'French',
      'h' => 'Hindi',
      'i' => 'Italian',
      'j' => 'Japanese',
      'p' => 'Brazilian Portuguese',
      'z' => 'Mandarin Chinese'
    }.freeze
    VOICES = {
      'a' => %w[af_heart af_alloy af_aoede af_bella af_jessica af_kore af_nicole af_nova af_river af_sarah af_sky am_adam am_echo am_eric am_fenrir am_liam am_michael am_onyx am_puck am_santa],
      'b' => %w[bf_alice bf_emma bf_isabella bf_lily bm_daniel bm_fable bm_george bm_lewis],
      'e' => %w[ef_dora em_alex em_santa],
      'f' => %w[ff_siwis],
      'h' => %w[hf_alpha hf_beta hm_omega hm_psi],
      'i' => %w[if_sara im_nicola],
      'j' => %w[jf_alpha jf_gongitsune jf_nezumi jf_tebukuro jm_kumo],
      'p' => %w[pf_dora pm_alex pm_santa],
      'z' => %w[zf_xiaobei zf_xiaoni zf_xiaoxiao zf_xiaoyi zm_yunjian zm_yunxi zm_yunxia zm_yunyang]
    }.freeze
    ESPEAK_LANGUAGES = %w[e f h i p].freeze
    MODEL_WARMUP = <<~PYTHON.freeze
      import sys
      sys.path.insert(0, sys.argv[3])
      from kokoro_model_source import load_pinned_pipeline
      load_pinned_pipeline(sys.argv[1], sys.argv[2])
      print("Kokoro model and voice are ready.")
    PYTHON

    def initialize(python: nil, language: nil, voice: nil)
      @requested_python = python
      @requested_language = language
      @requested_voice = voice
    end

    def install
      root = EngineRegistry.engine_root('kokoro')
      entry = EngineRegistry::ENGINES.find { |item| item.id == 'kokoro' }
      raise "Kokoro is already installed at #{root}" if EngineRegistry.installed?(entry)

      source_worker = File.expand_path('../kokoro_tts_worker.py', __dir__)
      raise "Kokoro worker not found: #{source_worker}" unless File.file?(source_worker)
      source_loader = File.expand_path('../kokoro_model_source.py', __dir__)
      raise "Kokoro model loader not found: #{source_loader}" unless File.file?(source_loader)
      source_protocol = File.expand_path('../tts_worker_protocol.py', __dir__)
      raise "TTS worker protocol not found: #{source_protocol}" unless File.file?(source_protocol)

      # Validate all user selections before creating an environment or downloading packages.
      language = choose_language
      check_espeak!(language)
      voice = choose_voice(language)

      python_command = find_python
      FileUtils.mkdir_p(root)
      venv_dir = File.join(root, 'venv')
      run!(*python_command, '-m', 'venv', venv_dir)
      python = venv_python(venv_dir)
      run!(python, '-m', 'pip', 'install', '--upgrade', 'pip')
      run!(python, '-m', 'pip', 'install', *PACKAGE_NAMES)

      # The warm-up and persistent worker must use the same pinned loader.
      FileUtils.cp(source_loader, File.join(root, 'kokoro_model_source.py'))
      FileUtils.cp(source_protocol, File.join(root, 'tts_worker_protocol.py'))
      puts 'Downloading the Kokoro model and selected voice...'
      env = { 'HF_HOME' => File.join(root, 'huggingface'), 'PYTORCH_ENABLE_MPS_FALLBACK' => '1' }
      output, error, status = Open3.capture3(env, python, '-c', MODEL_WARMUP, language, voice, root)
      raise "Could not load Kokoro model and voice: #{[output, error].join("\n").strip}" unless status.success?

      FileUtils.cp(source_worker, File.join(root, 'kokoro_tts_worker.py'))
      EngineRegistry.update_configuration('kokoro',
        'engine' => 'kokoro',
        'model' => 'hexgrad/Kokoro-82M',
        'language' => language,
        'language_name' => LANGUAGES.fetch(language),
        'voice' => voice,
        'languages' => LANGUAGES.keys,
        'voices' => VOICES.fetch(language)
      )

      puts
      puts "Kokoro installed in: #{root}"
      puts "Language: #{LANGUAGES.fetch(language)} (#{language})"
      puts "Default voice: #{voice}"
      puts 'Use: ruby bin/slovoklad-tts command kokoro'
      0
    rescue StandardError
      FileUtils.rm_rf(root) if root && File.directory?(root) && !EngineRegistry.installed?(EngineRegistry::ENGINES.find { |item| item.id == 'kokoro' })
      raise
    end

    private

    def choose_language
      if @requested_language
        raise "Unsupported Kokoro language code: #{@requested_language}. Available codes: #{LANGUAGES.keys.join(', ')}" unless LANGUAGES.key?(@requested_language)
        return @requested_language
      end
      unless $stdin.tty?
        raise "Choose a Kokoro language with --language. Available codes: #{LANGUAGES.keys.join(', ')}."
      end

      puts
      puts 'Available Kokoro languages:'
      LANGUAGES.each { |code, name| puts "  #{code}  #{name}" }
      loop do
        print 'Choose language code: '
        selected = $stdin.gets
        raise 'Input cancelled while choosing a Kokoro language.' unless selected

        selected = selected.strip
        return selected if LANGUAGES.key?(selected)

        puts "Invalid language code: #{selected.empty? ? '(empty)' : selected}. Choose one of: #{LANGUAGES.keys.join(', ')}."
      end
    end

    def choose_voice(language)
      voices = VOICES.fetch(language)
      if @requested_voice
        raise "Voice #{@requested_voice} is not available for #{LANGUAGES.fetch(language)}." unless voices.include?(@requested_voice)
        return @requested_voice
      end
      unless $stdin.tty?
        raise "Choose a Kokoro voice with --voice. Available: #{voices.join(', ')}."
      end

      puts
      puts "Available Kokoro voices for #{LANGUAGES.fetch(language)}:"
      voices.each { |voice| puts "  #{voice}" }
      loop do
        print 'Choose voice: '
        selected = $stdin.gets
        raise 'Input cancelled while choosing a Kokoro voice.' unless selected

        selected = selected.strip
        return selected if voices.include?(selected)

        puts "Invalid voice: #{selected.empty? ? '(empty)' : selected}. Choose one of: #{voices.join(', ')}."
      end
    end

    def check_espeak!(language)
      return unless ESPEAK_LANGUAGES.include?(language)
      return if executable_available?('espeak-ng')
      return if Gem.win_platform? && executable_available?('espeak-ng.exe')

      raise 'This Kokoro language requires espeak-ng. Install espeak-ng for your operating system, add it to PATH, then retry.'
    end

    def executable_available?(name)
      _output, _error, status = Open3.capture3(name, '--version')
      status.success?
    rescue Errno::ENOENT
      false
    end

    def find_python
      candidates = if @requested_python && !@requested_python.empty?
                     [[@requested_python]]
                   elsif Gem.win_platform?
                     [['py', '-3.12'], ['py', '-3.11'], ['py', '-3.10'], ['python3.12'], ['python3.11'], ['python3.10'], ['python']]
                   else
                     [['python3.12'], ['python3.11'], ['python3.10'], ['python3'], ['python']]
                   end

      candidates.each do |candidate|
        begin
          version, _err, status = Open3.capture3(*candidate, '--version')
          next unless status.success?

          match = version.match(/Python (\d+)\.(\d+)/)
          next unless match

          major = match[1].to_i
          minor = match[2].to_i
          if major == 3 && (10..12).cover?(minor)
            puts "Using #{version.strip} for Kokoro."
            return candidate
          end
        rescue Errno::ENOENT
          next
        end
      end

      if @requested_python && !@requested_python.empty?
        raise "Kokoro requires Python 3.10–3.12; #{@requested_python} is not a supported interpreter. Pass --python with a compatible Python executable."
      end

      raise 'Kokoro requires Python 3.10–3.12. Install the latest version of Python, then retry (for example: brew install python@3.12).'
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
