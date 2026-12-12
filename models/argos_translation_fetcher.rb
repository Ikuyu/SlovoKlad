# frozen_string_literal: true

require 'json'
require 'open3'
require 'rbconfig'

# Uses local Argos Translate models; no cloud account or API key is required.
class ArgosTranslationFetcher
  SCRIPT_PATH = File.expand_path('../scripts/argos_translate.py', __dir__)
  LANGUAGE_CODE = /\A[a-z]{2,3}(?:-[a-z0-9]{2,8})*\z/

  def initialize(python: ENV['ARGOS_PYTHON'])
    @python = python.to_s.strip
    @python = bundled_python if @python.empty?
  end

  def validate_language!(language_code)
    code = normalize_code(language_code)
    raise ArgumentError, 'Meaning language code must be a valid ISO language code.' unless code.match?(LANGUAGE_CODE)

    code
  end

  def fetch_meanings(verbs, source_language:, target_language:)
    source = validate_language!(source_language)
    target = validate_language!(target_language)
    words = Array(verbs).map { |verb| verb.infinitive.to_s.strip }.reject(&:empty?).uniq
    return {} if words.empty?

    input = JSON.generate(source: source, target: target, words: words)
    stdout, stderr, status = Open3.capture3(@python, SCRIPT_PATH, stdin_data: input)
    warn(stderr) if ENV['ARGOS_TRANSLATE_DEBUG'] == '1' && !stderr.to_s.empty?
    unless status.success?
      detail = stderr.to_s.strip
      detail = 'Unknown local translation error.' if detail.empty?
      raise IOError, "Argos Translate failed: #{detail}"
    end

    payload = JSON.parse(stdout)
    translations = payload['translations']
    raise IOError, 'Argos Translate returned an unexpected response.' unless translations.is_a?(Hash)

    translations.each_with_object({}) do |(word, translation), result|
      value = normalize_translation(translation)
      result[word] = value unless value.empty?
    end
  rescue JSON::ParserError
    raise IOError, 'Argos Translate returned invalid JSON.'
  end

  private

  def bundled_python
    root = File.expand_path('..', __dir__)
    windows = RbConfig::CONFIG['host_os'] =~ /mswin|mingw|cygwin/i
    candidate = windows ? File.join(root, '.venv', 'Scripts', 'python.exe') : File.join(root, '.venv', 'bin', 'python')
    return candidate if File.executable?(candidate)

    windows ? 'python' : 'python3'
  end

  def normalize_code(value)
    value.to_s.strip.downcase
  end

  # Keep generated meanings consistent with the lowercase vocabulary columns.
  # Remove sentence-final full stops, but retain punctuation inside a phrase.
  def normalize_translation(value)
    value.to_s.strip.downcase.sub(/[.。．…]+\z/, '').strip
  end
end
