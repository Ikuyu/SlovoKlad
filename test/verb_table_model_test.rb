# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/verb_table'

class VerbTableModelTest < Minitest::Test
  def test_study_status_defaults_to_false_and_round_trips
    verb = Verb.new(infinitive: 'go', forms: { 'Past Simple' => 'went' }, meaning: 'gaan')

    assert_equal false, verb.study
    assert_equal false, Verb.from_h(verb.to_h.transform_keys(&:to_s)).study
  end

  def test_legacy_verb_without_study_status_remains_compatible
    verb = Verb.from_h('infinitive' => 'go', 'forms' => { 'Past Simple' => 'went' }, 'meaning' => 'gaan')

    assert_equal false, verb.study
  end

  def test_verb_exposes_shared_table_renderer_fields
    verb = Verb.new(
      infinitive: 'gehen',
      forms: { 'Präteritum' => 'ging', 'Partizip II' => 'gegangen' },
      meaning: 'gaan'
    )

    assert_equal 'gehen', verb.term
    assert_equal 'ging · gegangen', verb.context
    assert_equal 'gaan', verb.meaning
  end

  def test_legacy_compact_extended_keys_are_ignored_and_not_serialized
    verb = Verb.from_h(
      'infinitive' => 'gehen',
      'forms' => { 'praeteritum' => 'ging' },
      'list_group' => 'extended'
    )
    table = VerbTable.from_h(
      'language' => 'de',
      'list_mode' => 'extended',
      'verbs' => [verb.to_h.transform_keys(&:to_s)]
    )

    refute_includes verb.to_h.keys, :list_group
    refute_includes table.to_h.keys, :list_mode
    assert_equal ['gehen'], table.verbs.map(&:infinitive)
  end

  def test_dataset_provenance_round_trips
    verb = Verb.new(infinitive: 'gehen', dataset_id: 'de-gehen', source_ids: ['hueber-a1'])
    restored = Verb.from_h(verb.to_h.transform_keys(&:to_s))

    assert_equal 'de-gehen', restored.dataset_id
    assert_equal ['hueber-a1'], restored.source_ids
  end

  def test_removing_seeded_verb_records_dataset_exclusion
    table = VerbTable.new(language: 'de')
    verb = Verb.new(infinitive: 'gehen', dataset_id: 'de-gehen')
    table.add_verb(verb)

    assert_same verb, table.remove_verb(verb.id)
    assert_equal ['de-gehen'], table.deleted_dataset_ids

    restored = VerbTable.from_h(table.to_h.transform_keys(&:to_s))
    assert_equal ['de-gehen'], restored.deleted_dataset_ids
  end

  def test_table_source_metadata_round_trips
    table = VerbTable.new(
      language: 'en',
      sources: [
        {
          'id' => 'pearson-focus',
          'title' => 'Focus',
          'publisher' => 'Pearson',
          'edition' => 'Second edition',
          'year' => 2024,
          'license' => 'All rights reserved'
        }
      ]
    )
    restored = VerbTable.from_h(table.to_h.transform_keys(&:to_s))

    assert_equal 'pearson-focus', restored.sources.first['id']
    assert_equal 'Pearson', restored.sources.first['publisher']
    assert_equal 2024, restored.sources.first['year']
  end

  def test_table_rejects_duplicate_source_ids
    assert_raises(ArgumentError) do
      VerbTable.new(
        language: 'en',
        sources: [{ 'id' => 'book-a' }, { 'id' => 'book-a' }]
      )
    end
  end

  def test_custom_table_structure_round_trips
    table = VerbTable.new(language: 'xx', name: 'My verbs', custom: true,
                          form_columns: ['Present', 'Past'])
    table.add_verb(Verb.new(infinitive: 'do', forms: { 'custom_0' => 'does', 'custom_1' => 'did' }))
    serialized = table.to_h.transform_keys(&:to_s)
    serialized['verbs'] = serialized['verbs'].map { |verb_data| verb_data.transform_keys(&:to_s) }
    restored = VerbTable.from_h(serialized)

    assert restored.custom
    assert_nil restored.name
    assert_equal ['Present', 'Past'], restored.form_columns
    assert_equal 'did', restored.verbs.first.forms['custom_1']
  end

  def test_legacy_table_defaults_to_predefined_and_empty_custom_columns
    table = VerbTable.from_h('language' => 'en', 'verbs' => [])

    refute table.custom
    assert_equal [], table.form_columns
  end

  def test_custom_table_rejects_duplicate_column_names
    assert_raises(ArgumentError) do
      VerbTable.new(language: 'xx', custom: true, form_columns: ['Past', 'past'])
    end
  end

  def test_nested_forms_are_flattened_for_table_display
    verb = Verb.new(
      infinitive: 'идти',
      forms: { 'Past' => { 'masculine' => 'шёл', 'feminine' => 'шла' } }
    )

    assert_equal 'шёл · шла', verb.context
  end
end
