# frozen_string_literal: true

require 'securerandom'

# A single verb and its language-specific principal forms.
class Verb
  attr_accessor :id, :study, :infinitive, :forms, :meaning, :meanings, :dataset_id, :source_ids

  def initialize(infinitive: '', forms: {}, meaning: '', meanings: {}, study: false, id: nil, dataset_id: nil, source_ids: [])
    @id = id || SecureRandom.uuid
    @study = study
    @infinitive = infinitive
    @forms = self.class.normalize_hash(forms)
    @meaning = meaning
    @meanings = self.class.normalize_meanings(meanings)
    @meanings['nl'] = meaning unless meaning.to_s.strip.empty? || @meanings.key?('nl')
    @dataset_id = dataset_id
    @source_ids = self.class.normalize_source_ids(source_ids)
  end

  def self.from_h(data, path = 'verb')
    unless data.is_a?(Hash)
      raise ArgumentError, "Invalid SlovoKlad library: #{path} must be an object."
    end

    infinitive = data.fetch('infinitive', '')
    forms = data.fetch('forms', {})
    meaning = data.fetch('meaning', '')
    meanings = data.fetch('meanings', {})
    study = data.fetch('study', false)
    dataset_id = data['dataset_id']
    source_ids = data.fetch('source_ids', [])

    unless study == true || study == false
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.study must be true or false."
    end
    unless infinitive.is_a?(String) && meaning.is_a?(String)
      raise ArgumentError, "Invalid SlovoKlad library: #{path} infinitive and meaning must be strings."
    end
    unless meanings.is_a?(Hash) && meanings.all? { |locale, text| locale.is_a?(String) && text.is_a?(String) }
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.meanings must map language codes to strings."
    end
    unless forms.is_a?(Hash)
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.forms must be an object."
    end
    unless dataset_id.nil? || (dataset_id.is_a?(String) && !dataset_id.strip.empty?)
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.dataset_id must be a non-empty string when provided."
    end
    unless source_ids.is_a?(Array) && source_ids.all? { |source_id| source_id.is_a?(String) && !source_id.strip.empty? }
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.source_ids must be an array of non-empty strings."
    end

    new(
      id: data['id'],
      infinitive: infinitive,
      forms: forms,
      meaning: meaning,
      meanings: meanings,
      study: study,
      dataset_id: dataset_id,
      source_ids: source_ids
    )
  end

  def self.normalize_meanings(value)
    raise ArgumentError, 'Verb meanings must be a hash.' unless value.is_a?(Hash)
    unless value.all? { |locale, text| (locale.is_a?(String) || locale.is_a?(Symbol)) && text.is_a?(String) }
      raise ArgumentError, 'Verb meanings must map language codes to strings.'
    end

    value.each_with_object({}) do |(locale, text), result|
      code = locale.to_s.strip.downcase
      raise ArgumentError, 'Verb meaning language codes must not be empty.' if code.empty?

      result[code] = text
    end
  end

  def meaning_for(language_code)
    code = language_code.to_s.strip.downcase
    @meanings[code] || (code == 'nl' ? @meaning : nil)
  end

  def set_meaning(language_code, text)
    code = language_code.to_s.strip.downcase
    raise ArgumentError, 'Meaning language code must not be empty.' if code.empty?
    raise ArgumentError, 'Meaning must be a string.' unless text.is_a?(String)

    @meanings[code] = text
    @meaning = text if code == 'nl'
    text
  end

  def self.normalize_source_ids(value)
    raise ArgumentError, 'Verb source_ids must be an array.' unless value.is_a?(Array)
    raise ArgumentError, 'Verb source_ids must contain non-empty strings.' unless value.all? { |item| item.is_a?(String) && !item.strip.empty? }

    value.map(&:strip).uniq
  end

  def self.normalize_hash(value)
    raise ArgumentError, 'Verb forms must be a hash.' unless value.is_a?(Hash)

    value.each_with_object({}) do |(key, item), result|
      unless key.is_a?(String) || key.is_a?(Symbol)
        raise ArgumentError, 'Verb form keys must be strings or symbols.'
      end

      result[key.to_s] = normalize_value(item)
    end
  end

  def self.normalize_value(value)
    case value
    when Hash
      normalize_hash(value)
    when Array
      value.map { |item| normalize_value(item) }
    when String, Numeric, TrueClass, FalseClass, NilClass
      value
    else
      raise ArgumentError, "Unsupported verb form value: #{value.class}."
    end
  end
  private_class_method :normalize_value

  # Compatibility with the shared Deck-table renderer and sorter.
  def term
    @infinitive
  end

  def context
    @forms.values.flat_map do |value|
      value.is_a?(Hash) ? value.values.flatten : Array(value)
    end.compact.map(&:to_s).reject(&:empty?).join(' · ')
  end

  def to_h
    {
      id: @id,
      study: @study,
      infinitive: @infinitive,
      forms: @forms,
      meaning: @meaning,
      meanings: @meanings,
      dataset_id: @dataset_id,
      source_ids: @source_ids
    }
  end
end

# A language-specific collection of verbs stored inside a Library.
class VerbTable
  attr_accessor :id, :language, :name, :verbs, :deleted_dataset_ids, :sources, :meaning_language,
                :custom, :form_columns

  def initialize(language:, name: nil, verbs: [], id: nil, deleted_dataset_ids: [], sources: [],
                 meaning_language: nil, custom: false, form_columns: [])
    @id = id || SecureRandom.uuid
    @language = language
    @custom = custom == true
    @form_columns = self.class.normalize_form_columns(form_columns)
    @meaning_language = meaning_language.nil? ? nil : meaning_language.to_s.strip.downcase
    raise ArgumentError, 'Verb-table meaning_language must not be empty.' if !meaning_language.nil? && @meaning_language.empty?
    # Custom tables are identified by their language code; legacy names are ignored.
    @name = @custom ? nil : name
    @verbs = verbs
    @deleted_dataset_ids = self.class.normalize_deleted_dataset_ids(deleted_dataset_ids)
    @sources = self.class.normalize_sources(sources)
  end

  def self.from_h(data, path = 'verb_table')
    unless data.is_a?(Hash)
      raise ArgumentError, "Invalid SlovoKlad library: #{path} must be an object."
    end

    language = data.fetch('language', '')
    name = data['name']
    verbs_data = data.fetch('verbs', [])
    deleted_dataset_ids = data.fetch('deleted_dataset_ids', [])
    sources = data.fetch('sources', [])
    meaning_language = data['meaning_language']
    custom = data.fetch('custom', false)
    form_columns = data.fetch('form_columns', [])

    unless custom == true || custom == false
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.custom must be true or false."
    end
    unless form_columns.is_a?(Array) && form_columns.all? { |column| column.is_a?(String) }
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.form_columns must be an array of strings."
    end
    unless meaning_language.nil? || (meaning_language.is_a?(String) && !meaning_language.strip.empty?)
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.meaning_language must be a non-empty language code when provided."
    end
    unless language.is_a?(String) && !language.strip.empty?
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.language must be a non-empty string."
    end
    unless name.nil? || name.is_a?(String)
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.name must be a string when provided."
    end
    unless verbs_data.is_a?(Array)
      raise ArgumentError, "Invalid SlovoKlad library: #{path}.verbs must be an array."
    end

    verbs = verbs_data.each_with_index.map do |verb_data, verb_index|
      Verb.from_h(verb_data, "#{path}.verbs[#{verb_index}]")
    end

    new(id: data['id'], language: language, name: name, verbs: verbs,
        deleted_dataset_ids: deleted_dataset_ids, sources: sources, meaning_language: meaning_language,
        custom: custom, form_columns: form_columns)
  end

  def self.normalize_form_columns(value)
    raise ArgumentError, 'Verb-table form_columns must be an array.' unless value.is_a?(Array)

    columns = value.map do |column|
      raise ArgumentError, 'Verb-table column names must be strings.' unless column.is_a?(String)

      column.strip
    end.reject(&:empty?)
    unless columns.map(&:downcase).uniq.length == columns.length
      raise ArgumentError, 'Verb-table column names must be unique.'
    end
    columns
  end

  def self.normalize_sources(value)
    unless value.is_a?(Array) && value.all? { |source| source.is_a?(Hash) }
      raise ArgumentError, 'Verb-table sources must be an array of objects.'
    end

    normalized = value.map do |source|
      source = source.transform_keys(&:to_s)
      source_id = source['id']
      unless source_id.is_a?(String) && !source_id.strip.empty?
        raise ArgumentError, 'Each verb-table source must have a non-empty id.'
      end

      source.each do |key, item|
        unless item.nil? || item.is_a?(String) || item.is_a?(Integer)
          raise ArgumentError, "Verb-table source field #{key} must be a string, integer, or null."
        end
      end
      source
    end

    ids = normalized.map { |source| source['id'] }
    raise ArgumentError, 'Verb-table source ids must be unique.' unless ids.uniq.length == ids.length

    normalized
  end

  def self.normalize_deleted_dataset_ids(value)
    unless value.is_a?(Array) && value.all? { |item| item.is_a?(String) && !item.strip.empty? }
      raise ArgumentError, 'Verb-table deleted_dataset_ids must be an array of non-empty strings.'
    end

    value.map(&:strip).uniq
  end

  # Resolve the language used for meanings, falling back for legacy tables.
  def effective_meaning_language(fallback_language)
    configured = @meaning_language.to_s.strip.downcase
    configured.empty? ? fallback_language.to_s.strip.downcase : configured
  end

  def add_verb(verb)
    raise ArgumentError, 'Expected a Verb instance.' unless verb.is_a?(Verb)

    @verbs << verb
    verb
  end

  def remove_verb(verb_id)
    removed = @verbs.find { |verb| verb.id == verb_id }
    if removed
      @verbs.delete(removed)
      if removed.dataset_id && !removed.dataset_id.empty?
        @deleted_dataset_ids << removed.dataset_id unless @deleted_dataset_ids.include?(removed.dataset_id)
      end
    end
    removed
  end

  def to_h
    {
      id: @id,
      language: @language,
      meaning_language: @meaning_language,
      custom: @custom,
      form_columns: @form_columns,
      name: @name,
      deleted_dataset_ids: @deleted_dataset_ids,
      sources: @sources,
      verbs: Array(@verbs).map(&:to_h)
    }
  end
end
