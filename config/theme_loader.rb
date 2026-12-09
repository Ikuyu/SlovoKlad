# frozen_string_literal: true

require 'ripper'

# Parses the deliberately small Ruby-hash subset used by *.theme.rb files.
# Theme files are data, not plugins: no Ruby code is ever evaluated.
module ThemeLoader
  MAX_FILE_SIZE = 64 * 1024
  MAX_ENTRIES = 64
  COLOR_PATTERN = /\A#[0-9a-fA-F]{6}\z/

  module_function

  def load_file(path)
    source = File.open(path, 'r:utf-8') do |file|
      raise ArgumentError, 'Custom theme file is too large.' if file.stat.size > MAX_FILE_SIZE

      content = file.read(MAX_FILE_SIZE + 1)
      raise ArgumentError, 'Custom theme file is too large.' if content.bytesize > MAX_FILE_SIZE

      content
    end

    parse(source)
  end

  def parse(source)
    syntax_tree = Ripper.sexp(source)
    statements = syntax_tree&.[](1)

    unless statements.is_a?(Array) && statements.length == 1
      raise ArgumentError, 'Custom theme must contain one literal hash.'
    end

    expression = statements.first
    unless expression.is_a?(Array) && expression[0] == :hash
      raise ArgumentError, 'Custom theme must contain one literal hash.'
    end

    associations = expression.dig(1, 1) if expression[1].is_a?(Array) && expression[1][0] == :assoclist_from_args
    unless associations.is_a?(Array) && !associations.empty? && associations.length <= MAX_ENTRIES
      raise ArgumentError, 'Custom theme must contain a non-empty hash with at most 64 entries.'
    end

    payload = {}
    associations.each do |association|
      unless association.is_a?(Array) && association[0] == :assoc_new
        raise ArgumentError, 'Custom theme contains an unsupported hash entry.'
      end

      key = parse_key(association[1])
      raise ArgumentError, "Duplicate custom theme key: #{key}" if payload.key?(key)

      value = parse_string(association[2])
      if key == :name
        raise ArgumentError, 'Custom theme name is invalid.' if value.empty? || value.length > 80
      elsif !COLOR_PATTERN.match?(value)
        raise ArgumentError, "Custom theme color for #{key} must be a #RRGGBB value."
      end

      payload[key] = value
    end

    unless payload.any? { |key, _value| key != :name }
      raise ArgumentError, 'Custom theme must define at least one color.'
    end

    payload
  end

  def parse_key(node)
    unless node.is_a?(Array) && node[0] == :@label && node[1].is_a?(String) && node[1].end_with?(':')
      raise ArgumentError, 'Custom theme keys must use simple labels (for example: background:).'
    end

    key = node[1].delete_suffix(':')
    raise ArgumentError, 'Custom theme key is invalid.' unless /\A[a-zA-Z_][a-zA-Z0-9_]*\z/.match?(key)

    key.to_sym
  end

  def parse_string(node)
    unless node.is_a?(Array) && node[0] == :string_literal &&
           node[1].is_a?(Array) && node[1][0] == :string_content &&
           node[1].length == 2 && node[1][1].is_a?(Array) &&
           node[1][1][0] == :@tstring_content
      raise ArgumentError, 'Custom theme values must be plain string literals.'
    end

    value = node[1][1][1]
    raise ArgumentError, 'Custom theme strings may not contain escapes.' if value.include?('\\')

    value
  end
end
