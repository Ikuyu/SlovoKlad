# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/verb_table'

class VerbLocalizedMeaningTest < Minitest::Test
  def test_legacy_meaning_is_read_as_dutch
    verb = Verb.from_h('infinitive' => 'work', 'meaning' => 'werken')

    assert_equal 'werken', verb.meaning_for('nl')
    assert_nil verb.meaning_for('de')
  end

  def test_meanings_are_selected_by_native_language
    verb = Verb.from_h(
      'infinitive' => 'work',
      'meanings' => { 'nl' => 'werken', 'de' => 'arbeiten' }
    )

    assert_equal 'werken', verb.meaning_for('nl')
    assert_equal 'arbeiten', verb.meaning_for('de')
    assert_nil verb.meaning_for('fr')
  end

  def test_set_meaning_normalizes_language_code_and_serializes
    verb = Verb.new(infinitive: 'work')
    verb.set_meaning(' DE ', 'arbeiten')

    assert_equal 'arbeiten', verb.meaning_for('de')
    assert_equal({ 'de' => 'arbeiten' }, verb.to_h[:meanings])
  end

  def test_verb_table_persists_meaning_language
    table = VerbTable.new(language: 'en', meaning_language: 'nl')
    restored = VerbTable.from_h(table.to_h.transform_keys(&:to_s))

    assert_equal 'nl', restored.meaning_language
    assert_equal 'nl', restored.to_h[:meaning_language]
  end

  def test_rejects_invalid_meanings
    assert_raises(ArgumentError) do
      Verb.from_h('infinitive' => 'work', 'meanings' => { 'nl' => 42 })
    end
  end
end
