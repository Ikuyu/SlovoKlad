# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require 'json'
require_relative '../models/verb_table_data_importer'

class VerbTableDataImportHarness
  include VerbTableDataImporter

  attr_reader :verb_tables, :selected_verb_table_id

  def create_verb_table(language:, select: false)
    table = VerbTable.new(language: language)
    (@verb_tables ||= []) << table
    @selected_verb_table_id = table.id if select || @selected_verb_table_id.nil?
    table
  end

  def select_verb_table(table_id)
    @selected_verb_table_id = table_id
  end
end

class LibraryVerbDatasetImportTest < Minitest::Test
  def setup
    @data_dir = Dir.mktmpdir('slovoklad-verb-data-')
    @library = VerbTableDataImportHarness.new
    @table = VerbTable.new(language: 'en')
  end

  def teardown
    FileUtils.remove_entry(@data_dir) if @data_dir && File.directory?(@data_dir)
  end

  def write_dataset(verbs, sources: [], meaning_language: 'nl')
    File.write(
      File.join(@data_dir, 'en.json'),
      JSON.generate(
        'schema_version' => 1,
        'language' => 'en',
        'meaning_language' => meaning_language,
        'sources' => sources,
        'verbs' => verbs
      )
    )
  end

  def test_language_import_creates_and_selects_only_the_requested_table
    write_dataset([
      {
        'infinitive' => 'go',
        'forms' => { 'past_simple' => 'went' },
        'meaning' => 'gaan'
      }
    ])

    table, changed, created = @library.import_verb_table_dataset('en', data_dir: @data_dir)

    assert_equal 'en', table.language
    assert_equal 1, changed
    assert_equal true, created
    assert_equal [table], @library.verb_tables
    assert_equal table.id, @library.selected_verb_table_id

    table, changed, created = @library.import_verb_table_dataset('en', data_dir: @data_dir)
    assert_equal 0, changed
    assert_equal false, created
    assert_equal 1, @library.verb_tables.length
  end

  def test_language_import_leaves_other_language_tables_untouched
    french_table = @library.create_verb_table(language: 'fr')
    french_verb = Verb.new(infinitive: 'aller', forms: { 'present_je' => 'vais' })
    french_table.add_verb(french_verb)
    write_dataset([
      {
        'infinitive' => 'go',
        'forms' => { 'past_simple' => 'went' },
        'meaning' => 'gaan'
      }
    ])

    @library.import_verb_table_dataset('en', data_dir: @data_dir)

    assert_equal [french_table.language, 'en'], @library.verb_tables.map(&:language)
    assert_same french_verb, french_table.verbs.first
    assert_equal 'vais', french_table.verbs.first.forms['present_je']
  end

  def test_imports_new_verbs_as_unselected_and_is_idempotent
    write_dataset([
      {
        'infinitive' => 'go',
        'dataset_id' => 'en-go',
        'source_ids' => ['pearson-irregular-verbs'],
        'forms' => { 'past_simple' => 'went', 'past_participle' => 'gone' },
        'meaning' => 'gaan',
        'study' => true,
      }
    ])

    assert_equal 1, @library.seed_verb_table_data(@table, data_dir: @data_dir)
    verb = @table.verbs.first
    assert_equal 'go', verb.infinitive
    assert_equal 'en-go', verb.dataset_id
    assert_equal ['pearson-irregular-verbs'], verb.source_ids
    assert_equal({ 'past_simple' => 'went', 'past_participle' => 'gone' }, verb.forms)
    assert_equal 'gaan', verb.meaning
    assert_equal false, verb.study
    assert_equal 0, @library.seed_verb_table_data(@table, data_dir: @data_dir)
    assert_equal 1, @table.verbs.length
  end

  def test_import_fills_missing_forms_without_overwriting_user_data
    existing = Verb.new(
      infinitive: 'go',
      forms: { 'past_simple' => '' },
      meaning: 'to move',
      study: true,
    )
    @table.add_verb(existing)
    write_dataset([
      {
        'infinitive' => 'go',
        'forms' => { 'past_simple' => 'went', 'past_participle' => 'gone' },
        'meaning' => '',
        'study' => false,
      }
    ])

    assert_equal 1, @library.seed_verb_table_data(@table, data_dir: @data_dir)
    assert_equal 'to move', existing.meaning
    assert_equal true, existing.study
    assert_equal 'went', existing.forms['past_simple']
    assert_equal 'gone', existing.forms['past_participle']
  end

  def test_deleted_seed_verb_is_not_reintroduced_by_later_import
    write_dataset([
      {
        'infinitive' => 'go',
        'dataset_id' => 'en-go',
        'forms' => { 'past_simple' => 'went' },
        'source_ids' => ['course-a']
      }
    ])

    assert_equal 1, @library.seed_verb_table_data(@table, data_dir: @data_dir)
    seeded = @table.verbs.first
    @table.remove_verb(seeded.id)

    assert_equal ['en-go'], @table.deleted_dataset_ids
    assert_equal 0, @library.seed_verb_table_data(@table, data_dir: @data_dir)
    assert_empty @table.verbs
  end

  def test_imports_source_metadata_and_preserves_user_filled_fields
    @table.sources << {
      'id' => 'pearson-focus',
      'title' => 'My edited title',
      'publisher' => ''
    }
    write_dataset(
      [],
      sources: [
        {
          'id' => 'pearson-focus',
          'title' => 'Focus',
          'publisher' => 'Pearson',
          'edition' => 'Second edition',
          'year' => 2024
        },
        {
          'id' => 'hueber-a1',
          'title' => 'Akademie Deutsch A1',
          'publisher' => 'Hueber'
        }
      ]
    )

    assert_equal 2, @library.seed_verb_table_data(@table, data_dir: @data_dir)
    assert_equal 'My edited title', @table.sources.first['title']
    assert_equal 'Pearson', @table.sources.first['publisher']
    assert_equal 'Second edition', @table.sources.first['edition']
    assert_equal 'hueber-a1', @table.sources.last['id']
  end

  def test_legacy_generator_source_is_attached_to_verbs_with_stable_ids
    File.write(
      File.join(@data_dir, 'en.json'),
      JSON.generate(
        'schema_version' => 1,
        'language' => 'en',
        'source' => {
          'name' => 'Wiktionary via Kaikki.org / Wiktextract',
          'edition' => 'Wiktionary dump',
          'snapshot' => '2026-10-01'
        },
        'verbs' => [
          {
            'infinitive' => 'be',
            'forms' => { 'past_simple' => 'was' }
          }
        ]
      )
    )

    assert_equal 2, @library.seed_verb_table_data(@table, data_dir: @data_dir)
    verb = @table.verbs.first
    assert_equal 'en:be', verb.dataset_id
    assert_equal ['wiktionary-kaikki-en'], verb.source_ids
    assert_equal 'Wiktionary dump', @table.sources.first['edition']
  end

  def test_explicit_replacement_imports_meanings_and_replaces_all_tables
    @library.instance_variable_set(:@verb_tables, [VerbTable.new(language: 'fr')])
    @library.instance_variable_set(:@selected_verb_table_id, 'old-table')
    File.write(
      File.join(@data_dir, 'en.json'),
      JSON.generate(
        'schema_version' => 1,
        'language' => 'en',
        'sources' => [{ 'id' => 'open-source-list', 'name' => 'Open source list' }],
        'verbs' => [
          { 'infinitive' => 'go', 'forms' => { 'past_simple' => 'went' },
            'meaning' => 'gaan', 'study' => true, 'source_ids' => ['open-source-list'] }
        ]
      )
    )

    assert_equal 1, @library.replace_verb_tables_from_datasets(data_dir: @data_dir)
    tables = @library.instance_variable_get(:@verb_tables)
    assert_equal ['en'], tables.map(&:language)
    assert_equal 'gaan', tables.first.verbs.first.meaning
    assert_equal false, tables.first.verbs.first.study
    assert_equal ['open-source-list'], tables.first.verbs.first.source_ids
    assert_equal tables.first.id, @library.instance_variable_get(:@selected_verb_table_id)
  end

  def test_replacement_is_atomic_when_a_dataset_is_invalid
    existing_table = VerbTable.new(language: 'fr')
    @library.instance_variable_set(:@verb_tables, [existing_table])
    @library.instance_variable_set(:@selected_verb_table_id, existing_table.id)
    File.write(
      File.join(@data_dir, 'en.json'),
      JSON.generate('schema_version' => 1, 'language' => 'de', 'verbs' => [])
    )

    assert_raises(ArgumentError) do
      @library.replace_verb_tables_from_datasets(data_dir: @data_dir)
    end
    assert_equal [existing_table], @library.instance_variable_get(:@verb_tables)
    assert_equal existing_table.id, @library.instance_variable_get(:@selected_verb_table_id)
  end

  def test_replacement_rejects_duplicate_lemmas
    write_dataset([
      { 'infinitive' => 'go', 'forms' => { 'past_simple' => 'went' } },
      { 'infinitive' => ' GO ', 'forms' => { 'past_simple' => 'went' } }
    ])

    assert_raises(ArgumentError) do
      @library.replace_verb_tables_from_datasets(data_dir: @data_dir)
    end
  end

  def test_staged_initial_datasets_import_verified_meanings_and_allow_unmatched_blanks
    initial_dir = File.expand_path('../data/verb_tables/initial', __dir__)
    imported_count = @library.replace_verb_tables_from_datasets(data_dir: initial_dir)
    tables = @library.instance_variable_get(:@verb_tables)

    assert_equal 746, imported_count
    assert_equal %w[en de ru fr es it he], tables.map(&:language)
    assert_equal [109, 133, 110, 100, 109, 100, 85], tables.map { |table| table.verbs.length }
    assert tables.all? { |table| table.sources.any? }
    assert tables.all? { |table| table.verbs.any? { |verb| verb.meanings.values.any? { |meaning| !meaning.strip.empty? } || !verb.meaning.strip.empty? } }
    assert tables.all? { |table| table.verbs.all? { |verb| !verb.source_ids.empty? } }

    english_be = tables.find { |table| table.language == 'en' }.verbs.find { |verb| verb.infinitive == 'be' }
    german_sein = tables.find { |table| table.language == 'de' }.verbs.find { |verb| verb.infinitive == 'sein' }
    russian_byt = tables.find { |table| table.language == 'ru' }.verbs.find { |verb| verb.infinitive == 'быть' }
    hebrew_lehiyot = tables.find { |table| table.language == 'he' }.verbs.find { |verb| verb.infinitive == 'להיות' }

    assert_equal 'zijn', english_be.meanings['nl']
    assert_equal 'zijn', german_sein.meanings['nl']
    assert_includes russian_byt.meanings['nl'], 'zijn'
    assert_equal '', hebrew_lehiyot.meanings['nl']
  end

  def test_missing_dataset_is_a_no_op
    assert_equal 0, @library.seed_verb_table_data(@table, data_dir: @data_dir)
    assert_empty @table.verbs
  end
end
