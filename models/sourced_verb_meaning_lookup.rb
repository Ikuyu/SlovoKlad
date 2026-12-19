# frozen_string_literal: true

require 'json'

# Uses previously researched, source-backed verb meanings before consulting
# machine-translation providers. Pair files share one schema, so this lookup
# works for any source/target language pair without language-specific code.
class SourcedVerbMeaningLookup
  DEFAULT_DATA_DIRECTORY = File.expand_path('../data/verb_meanings', __dir__)

  def initialize(fallback_lookup:, data_directory: DEFAULT_DATA_DIRECTORY)
    @fallback_lookup = fallback_lookup
    @data_directory = data_directory
    @pair_cache = {}
    @source_cache = {}
  end

  def lookup_many(requests)
    items = Array(requests)
    results = Array.new(items.length)
    fallback_indexes = []

    items.each_with_index do |request, index|
      source_language = request.fetch(:language).to_s.strip.downcase
      target_language = request.fetch(:target_language).to_s.strip.downcase
      lemma = normalize_lemma(request[:text] || request[:lemma])
      entry = pair_entries(source_language, target_language)[lemma]

      if entry
        meanings = Array(entry['meanings']).map { |meaning| meaning.to_s.strip }.reject(&:empty?)
        results[index] = if meanings.empty?
                           { error: 'The sourced verb entry has no usable meanings.' }
                         else
                           { meaning: meanings.join('; '), source_ids: Array(entry['source_ids']) }
                         end
      else
        fallback_indexes << index
      end
    end

    return results unless fallback_indexes.any? && @fallback_lookup

    fallback_requests = fallback_indexes.map { |index| items[index] }
    fallback_results = @fallback_lookup.lookup_many(fallback_requests)
    fallback_indexes.each_with_index do |original_index, fallback_index|
      results[original_index] = fallback_results[fallback_index] || {}
    end
    results
  end

  def lookup(language:, lemma:, target_language:)
    lookup_many([{ language: language, lemma: lemma, target_language: target_language }]).first
  end

  def close
    @fallback_lookup.close if @fallback_lookup&.respond_to?(:close)
  end

  def sources_for(source_ids)
    ids = Array(source_ids).map(&:to_s).uniq
    local_sources = ids.filter_map { |source_id| @source_cache[source_id] }
    fallback_ids = ids - local_sources.map { |source| source['id'] }
    fallback_sources = if @fallback_lookup && fallback_ids.any?
                         @fallback_lookup.sources_for(fallback_ids)
                       else
                         []
                       end
    (local_sources + Array(fallback_sources)).uniq { |source| source['id'] }
  end

  private

  def pair_entries(source_language, target_language)
    return {} unless valid_language_code?(source_language) && valid_language_code?(target_language)

    key = [source_language, target_language]
    return @pair_cache[key] if @pair_cache.key?(key)

    path = File.join(@data_directory, "#{source_language}-#{target_language}-research.json")
    @pair_cache[key] = if File.file?(path)
                         load_pair_file(path, source_language, target_language)
                       else
                         {}
                       end
  end

  def load_pair_file(path, source_language, target_language)
    document = JSON.parse(File.read(path, encoding: 'UTF-8'))
    unless document['source_language'] == source_language &&
           document['target_language'] == target_language &&
           document['entries'].is_a?(Array) && document['sources'].is_a?(Array)
      raise ArgumentError, "Invalid sourced verb research file: #{path}"
    end

    document['sources'].each do |source|
      next unless source.is_a?(Hash) && source['id'].is_a?(String)

      @source_cache[source['id']] = source
    end

    document['entries'].each_with_object({}) do |entry, index|
      next unless entry.is_a?(Hash) && entry['infinitive'].is_a?(String)

      lemma = normalize_lemma(entry['infinitive'])
      raise ArgumentError, "Duplicate sourced verb lemma #{lemma.inspect} in #{path}" if index.key?(lemma)

      index[lemma] = entry
    end
  rescue JSON::ParserError => e
    raise ArgumentError, "Invalid JSON in sourced verb research file #{path}: #{e.message}"
  end

  def normalize_lemma(value)
    value.to_s.strip.unicode_normalize(:nfc).downcase
  end

  def valid_language_code?(value)
    value.match?(/\A[a-z]{2,3}\z/)
  end
end
