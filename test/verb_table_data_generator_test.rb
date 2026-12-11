# frozen_string_literal: true

require 'minitest/autorun'
require 'tempfile'
require_relative '../scripts/generate_verb_table_data'
require_relative '../models/verb_table'

class VerbTableDataGeneratorTest < Minitest::Test
  def test_extracts_english_simple_past_and_past_participle
    record = {
      'lang_code' => 'en',
      'pos' => 'verb',
      'word' => 'go',
      'forms' => [
        { 'form' => 'goes', 'tags' => %w[present singular third-person] },
        { 'form' => 'went', 'tags' => %w[past] },
        { 'form' => 'gone', 'tags' => %w[participle past] }
      ]
    }

    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'en').first

    assert_equal 'go', verb['infinitive']
    assert_equal({ 'past_simple' => 'went', 'past_participle' => 'gone' }, verb['forms'])
    assert_equal '', verb['meaning']
    assert_equal false, verb['study']
    assert_equal 'extended', verb['list_group']
  end

  def test_extracts_german_indicative_preterite_and_participle
    record = {
      'lang_code' => 'de',
      'pos' => 'verb',
      'word' => 'gehen',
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
      'lang_code' => 'ru',
      'pos' => 'verb',
      'word' => 'ходить',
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
      'lang_code' => 'ru',
      'pos' => 'verb',
      'word' => 'сделать',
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

  def test_ignores_inflected_non_lemma_records
    record = {
      'lang_code' => 'ru',
      'pos' => 'verb',
      'word' => 'делаем',
      'forms' => [
        { 'form' => 'делаем', 'tags' => %w[canonical perfective] },
        { 'form' => 'делаю', 'tags' => %w[first-person present singular] }
      ],
      'senses' => [{ 'form_of' => [{ 'word' => 'делать' }], 'tags' => %w[form-of] }]
    }

    assert_empty VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'ru')
  end



  def test_keeps_lemma_when_principal_forms_are_missing
    record = {
      'lang_code' => 'en',
      'pos' => 'verb',
      'word' => 'befall',
      'forms' => [],
      'senses' => [{ 'glosses' => ['to happen to'] }]
    }

    verb = VerbTableDataGenerator.generate(input: jsonl_file(record), language: 'en').first

    assert_equal 'befall', verb['infinitive']
    assert_equal({}, verb['forms'])
    assert_equal false, verb['study']
  end

  def test_new_verbs_and_legacy_records_default_to_unselected
    assert_equal false, Verb.new.study
    assert_equal false, Verb.from_h({ 'infinitive' => 'go' }).study
  end

  def teardown
    Array(@temp_paths).each { |path| File.delete(path) if File.exist?(path) }
  end

  private

  def jsonl_file(record)
    file = Tempfile.new('verb-data')
    file.write(JSON.generate(record) + "\n")
    file.close
    (@temp_paths ||= []) << file.path
    file.path
  end
end
