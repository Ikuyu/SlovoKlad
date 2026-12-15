# frozen_string_literal: true

require 'fileutils'
require 'yaml'

# Stores credentials for external providers in the current working directory.
# The file is intentionally plain YAML, but is restricted to the current user.
class ProviderCredentialsStore
  FILE_NAME = '.slovoklad-credentials.yml'

  def initialize(directory: Dir.pwd)
    @path = File.join(directory, FILE_NAME)
  end

  def read(provider)
    data = load_data
    return {} unless data.is_a?(Hash)

    values = data[provider.to_s]
    values.is_a?(Hash) ? values.transform_keys(&:to_s) : {}
  end

  def write(provider, values)
    data = load_data
    data[provider.to_s] = values.each_with_object({}) do |(key, value), result|
      result[key.to_s] = value.to_s
    end

    directory = File.dirname(@path)
    FileUtils.mkdir_p(directory)
    temporary_path = "#{@path}.tmp.#{$$}"
    File.open(temporary_path, 'w', 0o600) do |file|
      file.write(YAML.dump(data))
      file.flush
      file.fsync
    end
    File.chmod(0o600, temporary_path)
    File.rename(temporary_path, @path)
    File.chmod(0o600, @path)
    true
  ensure
    File.delete(temporary_path) if defined?(temporary_path) && temporary_path && File.exist?(temporary_path)
  end

  private

  def load_data
    return {} unless File.file?(@path)

    YAML.safe_load(File.read(@path, encoding: 'UTF-8'), permitted_classes: [], aliases: false) || {}
  rescue Psych::Exception, SystemCallError
    {}
  end
end
