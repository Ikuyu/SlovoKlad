# frozen_string_literal: true

require 'minitest/autorun'
require 'tempfile'
require_relative '../scripts/generate_verb_table_data'
require_relative '../models/verb_table'

class VerbTableDataGeneratorTest < Minitest::Test
  def test_extracts_english_simple_past_and_past_participle
    record = {
      'lang_code' => 'en', 'pos' => 'verb', 'word' => 'go',
      'forms' => [
        { 'form' => 'goes', 'tags' => %w[present singular third-person] },
        { 'form' => 'went', 'tags' => %w[past] },
        { 'form' => 'gone', 'tags' => %w[participle past] }
      ]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'en').first
    assert_equal 'go', verb['infinitive']
    assert_equal({ 'past_simple' => 'went', 'past_participle' => 'gone' }, verb['forms'])
    refute verb.key?('meaning')
    refute verb.key?('meanings')
    assert_equal false, verb['study']
    assert_equal 'extended', verb['list_group']
  end

  def test_extracts_german_indicative_preterite_and_participle
    record = {
      'lang_code' => 'de', 'pos' => 'verb', 'word' => 'gehen',
      'forms' => [
        { 'form' => 'ging', 'pronouns' => ['ich'], 'tags' => %w[past] },
        { 'form' => 'ginge', 'pronouns' => ['ich'], 'tags' => %w[subjunctive-ii] },
        { 'form' => 'gegangen', 'tags' => %w[participle-2 perfect] }
      ]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'de').first
    assert_equal 'gehen', verb['infinitive']
    assert_equal({ 'praeteritum' => 'ging', 'partizip_ii' => 'gegangen' }, verb['forms'])
  end

  def test_extracts_russian_imperfective_present_and_past_forms
    record = {
      'lang_code' => 'ru', 'pos' => 'verb', 'word' => 'ходить',
      'categories' => [{ 'name' => 'Русские глаголы несовершенного вида' }],
      'forms' => [
        { 'form' => 'ходить', 'tags' => %w[canonical] },
        { 'form' => 'хожу', 'tags' => %w[first-person present singular] },
        { 'form' => 'ходил', 'tags' => %w[masculine past singular] },
        { 'form' => 'ходила', 'tags' => %w[feminine past singular] },
        { 'form' => 'ходило', 'tags' => %w[neuter past singular] },
        { 'form' => 'ходили', 'tags' => %w[masculine feminine neuter past] }
      ]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'ru').first
    assert_equal 'несовершенный', verb['forms']['aspect']
    assert_equal 'хожу', verb['forms']['present_first_person_singular']
    assert_equal 'ходил', verb['forms']['past_masculine']
    assert_equal 'ходила', verb['forms']['past_feminine']
    assert_equal 'ходило', verb['forms']['past_neuter']
    assert_equal 'ходили', verb['forms']['past_plural']
  end

  def test_maps_perfective_russian_first_person_present_to_future_field
    record = {
      'lang_code' => 'ru', 'pos' => 'verb', 'word' => 'сделать',
      'forms' => [
        { 'form' => 'сделать', 'tags' => %w[canonical perfective] },
        { 'form' => 'сделаю', 'tags' => %w[first-person present singular] }
      ]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'ru').first
    assert_equal 'совершенный', verb['forms']['aspect']
    assert_equal 'сделаю', verb['forms']['future_first_person_singular']
    refute verb['forms'].key?('present_first_person_singular')
  end

  def test_accepts_stress_marked_russian_infinitives
    record = {
      'lang_code' => 'ru', 'pos' => 'verb', 'word' => 'дела́ть',
      'categories' => [{ 'name' => 'Русские глаголы несовершенного вида' }],
      'forms' => [{ 'form' => 'делаю', 'tags' => %w[first-person present singular] }]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'ru').first
    assert_equal 'дела́ть', verb['infinitive']
  end

  def test_retains_russian_defective_verb_byt_without_an_aspect_template
    record = {
      'lang_code' => 'ru', 'pos' => 'verb', 'word' => 'быть',
      'forms' => [
        { 'form' => 'был', 'tags' => %w[masculine past singular] },
        { 'form' => 'была', 'tags' => %w[feminine past singular] },
        { 'form' => 'было', 'tags' => %w[neuter past singular] },
        { 'form' => 'были', 'tags' => %w[masculine feminine neuter past] }
      ]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'ru').first
    assert_equal 'быть', verb['infinitive']
    assert_equal 'несовершенный', verb['forms']['aspect']
    assert_equal 'был', verb['forms']['past_masculine']
    assert_equal 'была', verb['forms']['past_feminine']
    assert_equal 'были', verb['forms']['past_plural']
  end

  def test_rejects_russian_non_infinitives_and_records_without_aspect_or_forms
    records = [
      { 'word' => 'будучи', 'forms' => [], 'categories' => [] },
      { 'word' => 'ведущий', 'forms' => [], 'categories' => [] },
      { 'word' => 'делать', 'forms' => [{ 'form' => 'делает', 'tags' => %w[first-person present singular] }] },
      { 'word' => 'ходить', 'categories' => [{ 'name' => 'Русские глаголы несовершенного вида' }], 'forms' => [{ 'form' => 'ходить', 'tags' => %w[canonical] }] }
    ].map { |record| record.merge('lang_code' => 'ru', 'pos' => 'verb') }
    assert_empty VerbTableDataGenerator.generate(input: jsonl_file(*records), language: 'ru')
  end

  def test_rejects_english_dump_fragments_and_entries_without_principal_forms
    records = [
      { 'word' => "'a", 'forms' => [{ 'form' => 'x', 'tags' => %w[past] }] },
      { 'word' => 'A.', 'forms' => [{ 'form' => 'x', 'tags' => %w[past] }] },
      { 'word' => 'befall', 'forms' => [] }
    ].map { |record| record.merge('lang_code' => 'en', 'pos' => 'verb') }
    assert_empty VerbTableDataGenerator.generate(input: jsonl_file(*records), language: 'en')
  end

  def test_keeps_valid_multiword_verbs_in_extended_dataset
    record = {
      'lang_code' => 'en', 'pos' => 'verb', 'word' => 'back out',
      'forms' => [
        { 'form' => 'backed out', 'tags' => %w[past] },
        { 'form' => 'backed out', 'tags' => %w[participle past] }
      ]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'en').first
    assert_equal 'back out', verb['infinitive']
  end

  def test_ignores_inflected_non_lemma_records
    record = {
      'lang_code' => 'ru', 'pos' => 'verb', 'word' => 'делаем',
      'forms' => [
        { 'form' => 'делаем', 'tags' => %w[canonical perfective] },
        { 'form' => 'делаю', 'tags' => %w[first-person present singular] }
      ],
      'senses' => [{ 'form_of' => [{ 'word' => 'делать' }], 'tags' => %w[form-of] }]
    }
    assert_empty VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'ru')
  end


  def test_extracts_russian_begat_forms_without_present_tags
    record = {
      'lang_code' => 'ru', 'pos' => 'verb', 'word' => 'бежать',
      'forms' => [
        { 'form' => 'бегу́', 'tags' => %w[singular first-person] },
        { 'form' => 'бежа́л', 'tags' => %w[past masculine] },
        { 'form' => 'бежа́ла', 'tags' => %w[past feminine] },
        { 'form' => 'бежа́ло', 'tags' => %w[past neuter] },
        { 'form' => 'бежа́ли', 'tags' => %w[past masculine feminine neuter] }
      ]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'ru').first
    assert_equal 'несовершенный', verb['forms']['aspect']
    assert_equal 'бегу́', verb['forms']['present_first_person_singular']
    assert_equal 'бежа́л', verb['forms']['past_masculine']
    assert_equal 'бежа́ла', verb['forms']['past_feminine']
    assert_equal 'бежа́ло', verb['forms']['past_neuter']
    assert_equal 'бежа́ли', verb['forms']['past_plural']
  end

  def test_supplies_curated_forms_for_russian_dat_verb_without_dump_forms
    record = {
      'lang_code' => 'ru', 'pos' => 'verb', 'word' => 'дать',
      'categories' => [{ 'name' => 'Русские глаголы совершенного вида' }],
      'forms' => []
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'ru').first
    assert_equal 'совершенный', verb['forms']['aspect']
    assert_equal 'дам', verb['forms']['future_first_person_singular']
    assert_equal 'дал', verb['forms']['past_masculine']
    assert_equal 'дала', verb['forms']['past_feminine']
    assert_equal 'дало', verb['forms']['past_neuter']
    assert_equal 'дали', verb['forms']['past_plural']
  end

  def test_ignores_parenthesized_uncertain_german_forms
    record = {
      'lang_code' => 'de', 'pos' => 'verb', 'word' => 'abblatteln',
      'forms' => [
        { 'form' => '(blattelte ab)', 'tags' => %w[past], 'pronouns' => ['ich'] },
        { 'form' => 'abgeblattelt', 'tags' => %w[participle-2 perfect] }
      ]
    }
    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'de').first
    assert_equal({ 'partizip_ii' => 'abgeblattelt' }, verb['forms'])
  end

  def test_new_verbs_and_legacy_records_default_to_unselected
    assert_equal false, Verb.new.study
    assert_equal false, Verb.from_h({ 'infinitive' => 'go' }).study
  end

  def teardown
    Array(@temp_paths).each { |path| File.delete(path) if File.exist?(path) }
  end

  private

  def jsonl_file(*records)
    file = Tempfile.new('verb-data')
    records.each { |record| file.write(JSON.generate(record) + "\n") }
    file.close
    (@temp_paths ||= []) << file.path
    file.path
  end
end
