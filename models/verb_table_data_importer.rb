# frozen_string_literal: true

require 'json'
require_relative 'verb_table'
require_relative '../config/verb_language_templates'
require_relative 'google_cloud_translation_fetcher'

# Offline merge of packaged verb datasets into a user's language table.
module VerbTableDataImporter
  # Replace all verb tables from the explicitly selected initial datasets.
  # The library's vocabulary subjects are not touched. Build and validate every
  # table before assigning anything so a malformed file cannot partially replace data.
  def replace_verb_tables_from_datasets(data_dir: File.expand_path('../data/verb_tables/initial', __dir__), meaning_language: nil, meaning_fetcher: GoogleCloudTranslationFetcher.new)
    target_meaning_language = meaning_language.nil? ? nil : meaning_fetcher.validate_language!(meaning_language)
    existing_meanings = {}
    Array(@verb_tables).each do |existing_table|
      Array(existing_table.verbs).each do |existing_verb|
        key = [existing_table.language.to_s.downcase, normalize_verb_lemma(existing_verb.infinitive)]
        existing_meanings[key] ||= existing_verb.meanings.dup
        if !existing_verb.meaning.to_s.strip.empty? && existing_meanings[key]['nl'].to_s.strip.empty?
          existing_meanings[key]['nl'] = existing_verb.meaning
        end
      end
    end
    replacement_tables = []

    VerbLanguageTemplates.supported_languages.each do |language|
      data_path = File.join(data_dir, "#{language}.json")
      next unless File.file?(data_path)

      document = JSON.parse(File.read(data_path, encoding: 'UTF-8'))
      unless document.is_a?(Hash) && document['schema_version'] == 1 &&
             document['language'].to_s.downcase == language && document['verbs'].is_a?(Array) &&
             (document['sources'].nil? || document['sources'].is_a?(Array))
        raise ArgumentError, "Invalid initial verb dataset for language #{language}."
      end

      sources = document.fetch('sources', [])
      source_meaning_language = document.fetch('meaning_language', 'nl').to_s.strip.downcase
      unless source_meaning_language.match?(/\A[a-z]{2,3}\z/)
        raise ArgumentError, "Invalid meaning_language in #{language} initial dataset."
      end
      table = VerbTable.new(language: language, sources: sources, meaning_language: target_meaning_language)
      seen_dataset_ids = {}
      seen_lemmas = {}

      document['verbs'].each_with_index do |record, index|
        localized_record = localized_initial_verb_record(record, source_meaning_language)
        verb = Verb.from_h(localized_record, "data/#{language}.json.verbs[#{index}]")
        existing_meanings[[language, normalize_verb_lemma(verb.infinitive)]].to_h.each do |locale, value|
          verb.set_meaning(locale, value) if value.is_a?(String) && !value.strip.empty?
        end
        validate_verb_record_against_template!(verb, language, index)
        lemma = normalize_verb_lemma(verb.infinitive)
        raise ArgumentError, "Empty infinitive in #{language} dataset at index #{index}." if lemma.empty?

        verb.dataset_id ||= "#{language}:#{lemma}"
        raise ArgumentError, "Duplicate dataset ID #{verb.dataset_id} in #{language} dataset." if seen_dataset_ids[verb.dataset_id]
        raise ArgumentError, "Duplicate infinitive #{verb.infinitive} in #{language} dataset." if seen_lemmas[lemma]

        seen_dataset_ids[verb.dataset_id] = true
        seen_lemmas[lemma] = true
        default_source_id = sources.first && sources.first['id']
        verb.source_ids = (Array(verb.source_ids) + [default_source_id]).compact.uniq
        verb.study = false
        table.add_verb(verb)
      end

      if target_meaning_language
        missing_verbs = table.verbs.select { |verb| verb.meaning_for(target_meaning_language).to_s.strip.empty? }
        translations = meaning_fetcher.fetch_meanings(
          missing_verbs,
          source_language: language,
          target_language: target_meaning_language
        )
        translation_source_id = "google-cloud-translation-#{target_meaning_language}"
        unless translations.empty? || table.sources.any? { |source| source['id'] == translation_source_id }
          table.sources << {
            'id' => translation_source_id,
            'name' => "Google Cloud Translation (#{target_meaning_language})",
            'url' => 'https://cloud.google.com/translate',
            'edition' => 'Google Cloud Translation Basic',
            'license' => 'Google Cloud terms of service',
            'citation' => 'Machine translation via Google Cloud Translation; direct translation with English as an intermediate fallback.'
          }
        end
        missing_verbs.each do |verb|
          translation = translations[verb.infinitive]
          next unless translation && verb.meaning_for(target_meaning_language).to_s.strip.empty?

          verb.set_meaning(target_meaning_language, translation)
          verb.source_ids = (Array(verb.source_ids) + [translation_source_id]).uniq
        end
      end

      replacement_tables << table
    end

    raise ArgumentError, "No initial verb datasets found in #{data_dir}." if replacement_tables.empty?

    @verb_tables = replacement_tables
    @selected_verb_table_id = replacement_tables.first.id
    replacement_tables.sum { |table| table.verbs.length }
  end

  def localized_initial_verb_record(record, source_language)
    return record if source_language == 'nl' || !record.is_a?(Hash)

    localized = record.transform_keys(&:to_s)
    meanings = localized['meanings'] || {}
    return localized unless meanings.is_a?(Hash)

    legacy_meaning = localized['meaning'].to_s
    meanings = meanings.dup
    meanings[source_language] = legacy_meaning if !legacy_meaning.strip.empty? && !meanings.key?(source_language)
    localized['meaning'] = ''
    localized['meanings'] = meanings
    localized
  end


  # Fill only missing meanings in the user's existing verb tables.
  # Fetch all translations before mutating any table so API failures leave the library untouched.
  def fill_missing_verb_meanings(target_language:, meaning_fetcher: WiktionaryMeaningFetcher.new)
    target = meaning_fetcher.validate_language!(target_language)
    pending = []
    unsupported_languages = []
    added_count = 0
    missing_count = 0
    missing_by_language = Hash.new(0)

    Array(@verb_tables).each do |table|
      source_language = table.language.to_s.strip.downcase
      next if Array(table.verbs).empty?

      missing = table.verbs.select do |verb|
        verb.meaning_for(target).to_s.strip.empty?
      end
      next if missing.empty?

      if meaning_fetcher.respond_to?(:wiktionary_language_name) &&
         meaning_fetcher.wiktionary_language_name(source_language).nil?
        unsupported_languages << source_language
        missing_count += missing.length
        missing_by_language[source_language] += missing.length
        next
      end

      translations = meaning_fetcher.fetch_meanings(
        missing,
        source_language: source_language,
        target_language: target
      )
      pending << [table, missing, translations]
    end
    pending.each do |table, verbs, translations|
      source_id = "google-cloud-translation-#{target}"
      added_to_table = 0

      verbs.each do |verb|
        translation = translations[verb.infinitive]
        if translation && verb.meaning_for(target).to_s.strip.empty?
          verb.set_meaning(target, translation)
          verb.source_ids = (Array(verb.source_ids) + [source_id]).uniq
          added_count += 1
          added_to_table += 1
        else
          missing_count += 1
          missing_by_language[table.language.to_s.strip.downcase] += 1
        end
      end

      if added_to_table.positive?
        table.sources << {
          'id' => source_id,
          'name' => "Google Cloud Translation (#{target})",
          'url' => 'https://cloud.google.com/translate',
          'edition' => 'Google Cloud Translation Basic',
          'license' => 'Google Cloud terms of service',
          'citation' => 'Machine translation via Google Cloud Translation; direct translation with English as an intermediate fallback.'
        } unless table.sources.any? { |source| source['id'] == source_id }
        table.meaning_language = target
      end
    end

    { added: added_count, missing: missing_count, missing_by_language: missing_by_language, unsupported_languages: unsupported_languages.uniq }
  end

  # Merge packaged language data into a table without replacing user edits.
  # This is intentionally idempotent so newer bundled datasets can add entries
  # on a later launch while preserving meanings, study flags, and custom forms.
  def seed_verb_table_data(table, data_dir: File.expand_path('../data/verb_tables', __dir__))
    raise ArgumentError, 'Expected a VerbTable instance.' unless table.is_a?(VerbTable)
  
    language = table.language.to_s.strip.downcase
    return 0 unless VerbLanguageTemplates.supported?(language)
  
    data_path = File.join(data_dir, "#{language}.json")
    return 0 unless File.file?(data_path)
  
    document = JSON.parse(File.read(data_path, encoding: 'UTF-8'))
    unless document.is_a?(Hash) && document['schema_version'] == 1 &&
           document['language'].to_s.downcase == language && document['verbs'].is_a?(Array) &&
           (document['sources'].nil? || document['sources'].is_a?(Array))
      raise ArgumentError, "Invalid packaged verb dataset for language #{language}."
    end
  
    # Build an index once: generated datasets may contain thousands of verbs,
    # so scanning the entire table for every imported record would be quadratic.
    verbs_by_lemma = {}
    verbs_by_dataset_id = {}
    Array(table.verbs).each do |verb|
      key = normalize_verb_lemma(verb.infinitive)
      verbs_by_lemma[key] ||= verb unless key.empty?
      verbs_by_dataset_id[verb.dataset_id] ||= verb unless verb.dataset_id.to_s.empty?
    end
  
    dataset_sources = document.fetch('sources', [])
    if dataset_sources.empty? && document['source'].is_a?(Hash)
      legacy_source = document['source'].transform_keys(&:to_s)
      legacy_source['id'] ||= "wiktionary-kaikki-#{language}"
      dataset_sources = [legacy_source]
    end
    changed = merge_verb_table_sources(table, dataset_sources)
    default_source_id = dataset_sources.first && dataset_sources.first['id']

    document['verbs'].each_with_index do |record, index|
      incoming = Verb.from_h(record, "data/#{language}.json.verbs[#{index}]")
      validate_verb_record_against_template!(incoming, language, index)
      incoming.dataset_id ||= "#{language}:#{normalize_verb_lemma(incoming.infinitive)}"
      incoming.source_ids = (Array(incoming.source_ids) + [default_source_id]).compact.uniq
      lemma_key = normalize_verb_lemma(incoming.infinitive)
      next if lemma_key.empty?
  
      next if incoming.dataset_id && table.deleted_dataset_ids.include?(incoming.dataset_id)

      existing = if incoming.dataset_id && !incoming.dataset_id.empty?
                   verbs_by_dataset_id[incoming.dataset_id]
                 end
      existing ||= verbs_by_lemma[lemma_key]
      if existing
        merged_forms = merge_missing_verb_forms(existing.forms, incoming.forms)
        merged_source_ids = (Array(existing.source_ids) + Array(incoming.source_ids)).uniq
        merged_dataset_id = existing.dataset_id || incoming.dataset_id
        merged_meanings = merge_missing_verb_meanings(existing.meanings, incoming.meanings)
        merged_meaning = existing.meaning.to_s.strip.empty? ? incoming.meaning : existing.meaning
        next if merged_forms == existing.forms && merged_source_ids == existing.source_ids &&
                merged_dataset_id == existing.dataset_id && merged_meaning == existing.meaning &&
                merged_meanings == existing.meanings

        existing.forms = merged_forms
        existing.meaning = merged_meaning
        existing.meanings = merged_meanings
        existing.source_ids = merged_source_ids
        existing.dataset_id = merged_dataset_id
        verbs_by_dataset_id[existing.dataset_id] = existing unless existing.dataset_id.to_s.empty?
        changed += 1
      else
        incoming.study = false
        table.add_verb(incoming)
        verbs_by_lemma[lemma_key] = incoming
        changed += 1
      end
    end
  
    changed
  end
  
  def merge_verb_table_sources(table, incoming_sources)
    return 0 if incoming_sources.empty?

    existing_by_id = Array(table.sources).to_h { |source| [source['id'], source] }
    changed = 0

    incoming_sources.each do |source|
      unless source.is_a?(Hash) && source['id'].is_a?(String) && !source['id'].strip.empty?
        raise ArgumentError, 'Invalid source entry in packaged verb dataset.'
      end

      existing = existing_by_id[source['id']]
      if existing
        merged = source.each_with_object(existing.dup) do |(key, value), result|
          result[key] = value if result[key].nil? || result[key].to_s.strip.empty?
        end
        next if merged == existing

        index = table.sources.index(existing)
        table.sources[index] = merged
        existing_by_id[source['id']] = merged
        changed += 1
      else
        normalized = source.transform_keys(&:to_s)
        table.sources << normalized
        existing_by_id[normalized['id']] = normalized
        changed += 1
      end
    end

    changed
  end

  def validate_verb_record_against_template!(verb, language, index)
    template = VerbLanguageTemplates.fetch!(language)
    definitions = template[:fields]
    allowed_keys = definitions.map { |definition| definition[:key].to_s }
    unknown_keys = verb.forms.keys - allowed_keys

    unless unknown_keys.empty?
      raise ArgumentError,
            "Unknown form field(s) in #{language} dataset at index #{index}: #{unknown_keys.join(', ')}."
    end

    definitions.each do |definition|
      next unless definition[:required]

      conditions = definition[:applies_when]
      applicable = conditions.nil? || conditions.all? do |field_key, expected|
        verb.forms[field_key].to_s == expected.to_s
      end
      next unless applicable

      value = verb.forms[definition[:key]]
      if value.nil? || value.to_s.strip.empty?
        raise ArgumentError,
              "Missing required form #{definition[:key]} in #{language} dataset at index #{index}."
      end
    end
  end

  def normalize_verb_lemma(value)
    value.to_s.strip.unicode_normalize(:nfc).downcase
  end
  
  def merge_missing_verb_meanings(existing, incoming)
    existing.each_with_object(existing.dup) do |(locale, value), merged|
      merged[locale] = value
    end.tap do |merged|
      incoming.each do |locale, value|
        merged[locale] = value if merged[locale].to_s.strip.empty?
      end
    end
  end

  def merge_missing_verb_forms(existing, incoming)
    existing.each_with_object({}) do |(key, value), result|
      result[key] = value
    end.tap do |merged|
      incoming.each do |key, value|
        current = merged[key]
        if current.nil? || current.to_s.strip.empty?
          merged[key] = value
        elsif current.is_a?(Hash) && value.is_a?(Hash)
          merged[key] = merge_missing_verb_forms(current, value)
        end
      end
    end
  end
end
