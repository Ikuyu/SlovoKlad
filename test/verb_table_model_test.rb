# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/verb_table'

class VerbTableModelTest < Minitest::Test
  def test_study_status_defaults_to_true_and_round_trips
    verb = Verb.new(infinitive: 'go', forms: { 'Past Simple' => 'went' }, meaning: 'gaan')

    assert_equal true, verb.study
    assert_equal true, Verb.from_h(verb.to_h.transform_keys(&:to_s)).study
  end

  def test_legacy_verb_without_study_status_remains_compatible
    verb = Verb.from_h('infinitive' => 'go', 'forms' => { 'Past Simple' => 'went' }, 'meaning' => 'gaan')

    assert_equal true, verb.study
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

  def test_nested_forms_are_flattened_for_table_display
    verb = Verb.new(
      infinitive: 'идти',
      forms: { 'Past' => { 'masculine' => 'шёл', 'feminine' => 'шла' } }
    )

    assert_equal 'шёл · шла', verb.context
  end
end
