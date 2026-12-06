# frozen_string_literal: true

require 'yaml'

module Tts
  module EngineRegistry
    Engine = Struct.new(:id, :name, :description, :runtime, :languages, keyword_init: true)

    ENGINES = [
      Engine.new(
        id: 'piper',
        name: 'Piper',
        description: 'Lightweight local neural text-to-speech.',
        runtime: 'Python (piper-tts)',
        languages: 'Depends on the selected voice model'
      ),
      Engine.new(
        id: 'silero',
        name: 'Silero',
        description: 'Local neural speech synthesis; Russian is a primary use case.',
        runtime: 'Python and PyTorch',
        languages: 'Russian (v5_6_ru integration)'
      ),
      Engine.new(
        id: 'kokoro',
        name: 'Kokoro',
        description: 'Compact multilingual neural text-to-speech with language-specific voices.',
        runtime: 'Python',
        languages: 'American/British English, Japanese, Chinese, Spanish, French, Hindi, Italian, Portuguese'
      ),
      Engine.new(
        id: 'qwen3',
        name: 'Qwen3-TTS',
        description: 'Multilingual neural speech synthesis with higher resource requirements.',
        runtime: 'Python; backend depends on platform',
        languages: 'Multilingual, including Russian'
      )
    ].freeze

    module_function

    def data_root
      if Gem.win_platform?
        base = ENV['LOCALAPPDATA'].to_s
        base = File.join(Dir.home, 'AppData', 'Local') if base.empty?
      elsif RUBY_PLATFORM.include?('darwin')
        base = File.join(Dir.home, 'Library', 'Application Support')
      else
        base = ENV['XDG_DATA_HOME'].to_s
        base = File.join(Dir.home, '.local', 'share') if base.empty?
      end

      File.join(base, 'SlovoKlad', 'tts')
    end

    def engine_root(id)
      engine = ENGINES.find { |item| item.id == id.to_s }
      raise ArgumentError, "Unknown TTS engine: #{id}" unless engine

      File.join(data_root, engine.id)
    end

    def installed?(engine)
      File.file?(File.join(engine_root(engine.id), '.slovoklad-engine.yml'))
    end

    def configuration(id)
      path = File.join(engine_root(id), '.slovoklad-engine.yml')
      return {} unless File.file?(path)

      YAML.safe_load_file(path, permitted_classes: [], aliases: false) || {}
    rescue Psych::Exception => error
      raise "Could not read TTS engine configuration at #{path}: #{error.message}"
    end

    def update_configuration(id, values)
      path = File.join(engine_root(id), '.slovoklad-engine.yml')
      current = configuration(id)
      File.write(path, YAML.dump(current.merge(values.transform_keys(&:to_s))))
    end
  end
end
