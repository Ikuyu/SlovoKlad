# frozen_string_literal: true

require 'yaml'
require 'fileutils'
require 'tempfile'

module Tts
  module EngineRegistry
    Engine = Struct.new(:id, :name, :description, :runtime, :languages, keyword_init: true)

    MAX_CONFIGURATION_FILE_SIZE = 1024 * 1024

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
      )
    ].freeze

    module_function

    def data_root(platform: RUBY_PLATFORM, windows: Gem.win_platform?, env: ENV, home: Dir.home)
      if windows
        base = env['LOCALAPPDATA'].to_s
        base = File.join(home, 'AppData', 'Local') if base.empty?
      elsif platform.include?('darwin')
        base = File.join(home, 'Library', 'Application Support')
      else
        base = env['XDG_DATA_HOME'].to_s
        base = File.join(home, '.local', 'share') if base.empty?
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

      raw_yaml = File.open(path, 'r:utf-8') do |file|
        if file.stat.size > MAX_CONFIGURATION_FILE_SIZE
          raise ArgumentError, 'TTS engine configuration exceeds the maximum supported size of 1 MiB.'
        end

        content = file.read(MAX_CONFIGURATION_FILE_SIZE + 1)
        if content.bytesize > MAX_CONFIGURATION_FILE_SIZE
          raise ArgumentError, 'TTS engine configuration exceeds the maximum supported size of 1 MiB.'
        end

        content
      end

      parsed = YAML.safe_load(raw_yaml, permitted_classes: [], aliases: false)
      unless parsed.nil? || parsed.is_a?(Hash)
        raise ArgumentError, 'TTS engine configuration must contain a YAML mapping.'
      end

      parsed || {}
    rescue Psych::Exception, ArgumentError => error
      raise "Could not read TTS engine configuration at #{path}: #{error.message}"
    end

    def update_configuration(id, values)
      path = File.join(engine_root(id), '.slovoklad-engine.yml')
      current = configuration(id)
      serialized = YAML.dump(current.merge(values.transform_keys(&:to_s)))
      directory = File.dirname(path)

      FileUtils.mkdir_p(directory)
      Tempfile.create(['.slovoklad-engine-', '.tmp'], directory) do |temp_file|
        temp_file.chmod(0o600)
        temp_file.write(serialized)
        temp_file.flush
        temp_file.fsync
        temp_file.close
        File.rename(temp_file.path, path)
      end

      begin
        File.open(directory) { |dir| dir.fsync }
      rescue SystemCallError, IOError, NotImplementedError
        nil
      end

      true
    end
  end
end
