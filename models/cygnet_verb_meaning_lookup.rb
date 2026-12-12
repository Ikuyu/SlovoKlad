# frozen_string_literal: true

require 'json'

# Offline lookup of Cygnet-verified verb lemmas packaged with the application.
# Only records carrying Cygnet provenance can populate a meaning.
class CygnetVerbMeaningLookup
  def initialize(data_dir: File.expand_path('../data/verb_tables/initial', __dir__))
    @entries = {}
    @sources = {}
    load_datasets(data_dir)
  end

  def lookup(language:, lemma:, target_language:)
    language_code = normalize_language(language)
    target_code = normalize_language(target_language)
    key = [language_code, normalize_lemma(lemma)]
    return nil if key.last.empty?

    record = @entries.dig(key, target_code)
    return nil unless record

    record
  end

  def sources_for(source_ids)
    Array(source_ids).filter_map { |source_id| @sources[source_id] }.map(&:dup)
  end

  private

  def load_datasets(data_dir)
    paths = Dir.glob(File.join(data_dir, '*.json')).sort
    paths.each do |path|
      document = JSON.parse(File.read(path, encoding: 'UTF-8'))
      language = normalize_language(document['language'])
      next if language.empty? || !document['verbs'].is_a?(Array)

      Array(document['sources']).each do |source|
        next unless source.is_a?(Hash) && source['id'].to_s.start_with?('cygnet-')

        @sources[source['id']] = source.transform_keys(&:to_s)
      end

      document['verbs'].each do |verb|
        next unless verb.is_a?(Hash)

        source_ids = Array(verb['source_ids']).grep(/\Acygnet-/).uniq
        next if source_ids.empty?

        lemma = normalize_lemma(verb['infinitive'])
        next if lemma.empty?

        meanings = verb['meanings']
        next unless meanings.is_a?(Hash)

        meanings.each do |target_language, meaning|
          target_code = normalize_language(target_language)
          next if target_code.empty? || !meaning.is_a?(String) || meaning.strip.empty?

          add_entry(language, lemma, target_code, meaning, source_ids)
        end

        legacy_language = normalize_language(document['meaning_language'])
        legacy_meaning = verb['meaning']
        if !legacy_language.empty? && legacy_meaning.is_a?(String) && !legacy_meaning.strip.empty?
          add_entry(language, lemma, legacy_language, legacy_meaning, source_ids)
        end
      end
    end
  end

  def add_entry(language, lemma, target_language, meaning, source_ids)
    key = [language, lemma]
    targets = (@entries[key] ||= {})
    existing = targets[target_language]
    alternatives = (existing ? existing[:meaning].split(';') : []) + meaning.split(';')
    normalized = alternatives.map(&:strip).reject(&:empty?).uniq
    ids = (existing ? existing[:source_ids] : []) + source_ids
    targets[target_language] = {
      meaning: normalized.join('; '),
      source_ids: ids.uniq
    }
  end

  def normalize_language(value)
    value.to_s.strip.downcase
  end

  def normalize_lemma(value)
    value.to_s.unicode_normalize(:nfd).downcase.gsub(/\p{Mn}/, '').strip
  end
end
