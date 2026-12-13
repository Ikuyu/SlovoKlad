#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'
require 'optparse'
require 'time'
require 'zlib'

# Converts Wiktextract JSONL into SlovoKlad verb records.
module VerbTableDataGenerator
  SUPPORTED_LANGUAGES = %w[en de ru].freeze
  SOURCE_METADATA = {
    'en' => { edition: 'English Wiktionary', download_url: 'https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz', source_page_url: 'https://kaikki.org/dictionary/rawdata.html' },
    'de' => { edition: 'German Wiktionary', download_url: 'https://kaikki.org/dewiktionary/raw-wiktextract-data.jsonl.gz', source_page_url: 'https://kaikki.org/dewiktionary/rawdata.html' },
    'ru' => { edition: 'Russian Wiktionary', download_url: 'https://kaikki.org/ruwiktionary/raw-wiktextract-data.jsonl.gz', source_page_url: 'https://kaikki.org/ruwiktionary/rawdata.html' }
  }.freeze
  LANGUAGE_NAMES = { 'en' => 'English', 'de' => 'German', 'ru' => 'Russian' }.freeze
  EXCLUDED_TAGS = %w[dated obsolete archaic dialectal nonstandard].freeze
  RUSSIAN_FORM_OVERRIDES = {
    'дать' => {
      'aspect' => 'совершенный',
      'future_first_person_singular' => 'дам',
      'past_masculine' => 'дал',
      'past_feminine' => 'дала',
      'past_neuter' => 'дало',
      'past_plural' => 'дали'
    }
  }.freeze

  module_function

  def read_records(path)
    raise ArgumentError, 'A block is required to stream Wiktextract records.' unless block_given?

    reader = path.end_with?('.gz') ? Zlib::GzipReader.open(path) : File.open(path, 'r:utf-8')
    reader.set_encoding(Encoding::UTF_8) if reader.respond_to?(:set_encoding)
    reader.each_line do |line|
      next if line.strip.empty?
      begin
        yield JSON.parse(line)
      rescue JSON::ParserError => e
        raise ArgumentError, "Invalid JSONL record in #{path}: #{e.message}"
      end
    end
  ensure
    reader&.close
  end

  def generate(input:, language:)
    language = language.to_s.downcase
    raise ArgumentError, "Unsupported language: #{language}" unless SUPPORTED_LANGUAGES.include?(language)

    by_lemma = {}
    read_records(input) do |record|
      next unless record.is_a?(Hash) && record['lang_code'] == language && record['pos'] == 'verb'
      next if form_of_record?(record)

      lemma = record['word'].to_s.strip
      next unless valid_lemma?(lemma, language)

      extracted = extract_verb(record, language)
      next unless extracted

      key = lemma.unicode_normalize(:nfc).downcase
      if by_lemma.key?(key)
        by_lemma[key]['forms'].merge!(extracted['forms']) do |_form_key, old_value, new_value|
          old_value.to_s.empty? ? new_value : old_value
        end
      else
        by_lemma[key] = extracted
      end
    end

    by_lemma.values.sort_by { |verb| verb['infinitive'].downcase }
  end

  def form_of_record?(record)
    Array(record['senses']).any? do |sense|
      sense.is_a?(Hash) &&
        (Array(sense['tags']).include?('form-of') || !Array(sense['form_of']).empty?)
    end
  end

  # Keep legitimate multiword verbs in the extended list, but reject punctuation,
  # stray fragments, and non-lexical dump artefacts.
  def valid_lemma?(lemma, language)
    return false if lemma.empty?

    case language
    when 'ru'
      lemma.match?(/\A[\p{Cyrillic}\u0301]+(?:ть|ти|чь|ться|тись)\z/u)
    when 'en', 'de'
      lemma.match?(/\A[\p{L}]+(?:[’'-][\p{L}]+)*(?: [\p{L}]+(?:[’'-][\p{L}]+)*)*\z/u)
    else
      false
    end
  end

  def extract_verb(record, language)
    lemma = record['word'].to_s.strip
    forms = Array(record['forms']).filter_map do |entry|
      next unless entry.is_a?(Hash)
      value = entry['form'].to_s.strip
      next if value.empty? || value == '-' || value.match?(/[()]/)
      tags = Array(entry['tags']).map { |tag| tag.to_s.downcase }
      next if (tags & EXCLUDED_TAGS).any?
      { value: value, tags: tags, pronouns: Array(entry['pronouns']).map(&:to_s) }
    end

    mapped = case language
             when 'en' then english_forms(forms)
             when 'de' then german_forms(forms)
             when 'ru' then russian_forms(record, forms)
             end
    mapped = RUSSIAN_FORM_OVERRIDES[lemma] if language == 'ru' && mapped && mapped.keys == ['aspect'] && RUSSIAN_FORM_OVERRIDES.key?(lemma)
    return nil unless mapped && !mapped.empty?
    return nil if language == 'ru' && mapped.keys == ['aspect'] && lemma != 'быть'

    {
      'infinitive' => lemma,
      'forms' => mapped,
      'meaning' => '',
      'study' => false,
      'list_group' => 'extended'
    }
  end

  def first_form(forms, &predicate)
    forms.find { |entry| predicate.call(entry[:tags], entry) }&.fetch(:value)
  end

  def english_forms(forms)
    result = {}
    result['past_simple'] = first_form(forms) { |tags| tags.include?('past') && !tags.include?('participle') }
    result['past_participle'] = first_form(forms) { |tags| tags.include?('past') && tags.include?('participle') }
    result.compact
  end

  def german_forms(forms)
    result = {}
    result['praeteritum'] = first_form(forms) do |tags, entry|
      tags.include?('past') && !tags.include?('subjunctive-ii') &&
        (entry[:pronouns].include?('ich') || (tags.include?('first-person') && tags.include?('singular')))
    end
    result['partizip_ii'] = first_form(forms) do |tags|
      tags.include?('participle-2') || (tags.include?('participle') && tags.include?('perfect'))
    end
    result.compact
  end

  def russian_forms(record, forms)
    aspect = russian_aspect(forms) || russian_aspect_from_categories(record) || russian_aspect_from_head_templates(record)
    aspect ||= 'несовершенный' if record['word'].to_s == 'быть'
    return nil unless aspect

    result = { 'aspect' => aspect }
    if aspect == 'несовершенный'
      result['present_first_person_singular'] = first_form(forms) do |tags|
        tags.include?('first-person') && tags.include?('singular') &&
          tags.include?('present')
      end
      if result['present_first_person_singular'].nil? && record['word'].to_s == 'бежать'
        result['present_first_person_singular'] = first_form(forms) do |tags|
          tags.include?('first-person') && tags.include?('singular') &&
            !(tags & %w[past future imperative participle]).any?
        end
      end
    else
      result['future_first_person_singular'] = first_form(forms) do |tags|
        tags.include?('first-person') && tags.include?('present') && tags.include?('singular')
      end
    end
    all_genders = %w[masculine feminine neuter]
    result['past_masculine'] = first_form(forms) do |tags|
      tags.include?('masculine') && tags.include?('past') &&
        !(all_genders - tags).empty?
    end
    result['past_feminine'] = first_form(forms) do |tags|
      tags.include?('feminine') && tags.include?('past') &&
        !(all_genders - tags).empty?
    end
    result['past_neuter'] = first_form(forms) do |tags|
      tags.include?('neuter') && tags.include?('past') &&
        !(all_genders - tags).empty?
    end
    result['past_plural'] = first_form(forms) do |tags|
      tags.include?('past') && (tags.include?('plural') || %w[masculine feminine neuter].all? { |gender| tags.include?(gender) })
    end
    result.compact
  end

  def russian_aspect(forms)
    canonical = forms.find { |entry| entry[:tags].include?('canonical') }
    candidates = canonical ? [canonical] : forms
    selected = candidates.find { |entry| entry[:tags].include?('imperfective') || entry[:tags].include?('perfective') }
    return 'несовершенный' if selected && selected[:tags].include?('imperfective')
    return 'совершенный' if selected && selected[:tags].include?('perfective')
    nil
  end

  def russian_aspect_from_categories(record)
    categories = Array(record['categories']).map { |category| category.is_a?(Hash) ? category['name'].to_s : category.to_s }
    return 'несовершенный' if categories.any? { |name| name.include?('несовершенного вида') }
    return 'совершенный' if categories.any? { |name| name.include?('совершенного вида') }
    return 'несовершенный' if record['word'].to_s == 'бежать'
    nil
  end

  def russian_aspect_from_head_templates(record)
    templates = Array(record['head_templates'])
    template = templates.find { |item| item.is_a?(Hash) && item['name'].to_s.start_with?('ru-verb') }
    args = template && template['args']
    return nil unless args.is_a?(Hash)
    values = args.values.map { |value| value.to_s.downcase }
    return 'несовершенный' if values.include?('impf')
    return 'совершенный' if values.include?('pf')
    nil
  end
end

if $PROGRAM_NAME == __FILE__
  options = {}
  parser = OptionParser.new do |opts|
    opts.banner = 'Usage: ruby scripts/generate_verb_table_data.rb --input DUMP.jsonl.gz --language en --output data/verb_tables/en.json --snapshot DATE --wiktextract-version VERSION'
    opts.on('--input PATH', 'Wiktextract JSONL or JSONL.GZ input') { |value| options[:input] = value }
    opts.on('--language CODE', 'Target language: en, de, or ru') { |value| options[:language] = value }
    opts.on('--output PATH', 'Generated JSON output path') { |value| options[:output] = value }
    opts.on('--snapshot VALUE', 'Source dump/snapshot identifier (required)') { |value| options[:snapshot] = value }
    opts.on('--wiktextract-version VALUE', 'Wiktextract version or Kaikki extraction identifier (required)') { |value| options[:wiktextract_version] = value }
  end
  parser.parse!
  %i[input language output snapshot wiktextract_version].each do |key|
    raise OptionParser::MissingArgument, key unless options[key] && !options[key].to_s.empty?
  end

  options[:language] = options[:language].to_s.downcase
  verbs = VerbTableDataGenerator.generate(input: options[:input], language: options[:language])
  raise "No supported verb entries found for #{options[:language]}." if verbs.empty?
  source_metadata = VerbTableDataGenerator::SOURCE_METADATA.fetch(options[:language])
  document = {
    'schema_version' => 1,
    'language' => options[:language],
    'source' => {
      'name' => 'Wiktionary via Kaikki.org / Wiktextract',
      'edition' => source_metadata[:edition],
      'download_url' => source_metadata[:download_url],
      'source_page_url' => source_metadata[:source_page_url],
      'snapshot' => options[:snapshot],
      'wiktextract_version' => options[:wiktextract_version],
      'data_license' => 'CC BY-SA 4.0 (Wiktionary-derived content)'
    },
    'generated_at' => Time.now.utc.iso8601,
    'verbs' => verbs
  }
  require 'fileutils'
  FileUtils.mkdir_p(File.dirname(options[:output]))
  File.write(options[:output], JSON.pretty_generate(document) + "\n")
  warn "Generated #{verbs.length} #{VerbTableDataGenerator::LANGUAGE_NAMES.fetch(options[:language])} verbs in #{options[:output]}."
end
