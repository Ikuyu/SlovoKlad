# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../config/verb_language_templates'

class VerbLanguageTemplatesTest < Minitest::Test
  def test_exposes_the_initial_supported_languages
    assert_equal %w[en de ru fr es it he], VerbLanguageTemplates.supported_languages
  end

  def test_normalizes_language_codes
    assert VerbLanguageTemplates.supported?(' DE ')
    assert_equal 'Deutsch', VerbLanguageTemplates.fetch('DE')[:language_name]
  end

  def test_english_template_uses_english_grammar_labels
    template = VerbLanguageTemplates.fetch!('en')

    assert_equal %w[past_simple past_participle], template[:fields].map { |field| field[:key] }
    assert_equal ['Past Simple', 'Past Participle'], template[:fields].map { |field| field[:label] }
    assert_equal 'Betekenis', template[:meaning_label]
  end

  def test_german_template_uses_german_grammar_labels
    template = VerbLanguageTemplates.fetch!('de')

    assert_equal %w[praeteritum partizip_ii hilfsverb], template[:fields].map { |field| field[:key] }
    assert_equal ['Präteritum', 'Partizip II', 'Hilfsverb (haben / sein)'], template[:fields].map { |field| field[:label] }
    assert_equal %w[haben sein], template[:fields].last[:options]
  end

  def test_russian_template_distinguishes_aspect_and_applicable_reference_forms
    template = VerbLanguageTemplates.fetch!('ru')
    fields = template[:fields].to_h { |field| [field[:key], field] }

    assert_equal %w[несовершенный совершенный], fields['aspect'][:options]
    assert_equal 'несовершенный', fields['present_first_person_singular'].dig(:applies_when, 'aspect')
    assert_equal 'совершенный', fields['future_first_person_singular'].dig(:applies_when, 'aspect')
  end

  def test_french_template_represents_the_compound_past_auxiliary
    template = VerbLanguageTemplates.fetch!('fr')
    fields = template[:fields].to_h { |field| [field[:key], field] }

    assert_equal 'Participe passé', fields['past_participle'][:label]
    assert_equal 'Passé composé (je)', fields['passe_compose_first_person_singular'][:label]
    assert_equal %w[avoir être], fields['auxiliary'][:options]
  end

  def test_spanish_template_uses_spanish_learner_forms
    template = VerbLanguageTemplates.fetch!('es')

    assert_equal %w[present_first_person_singular preterite_first_person_singular past_participle],
                 template[:fields].map { |field| field[:key] }
  end

  def test_italian_template_represents_auxiliary_choice
    template = VerbLanguageTemplates.fetch!('it')
    auxiliary = template[:fields].find { |field| field[:key] == 'auxiliary' }

    assert_equal %w[avere essere], auxiliary[:options]
  end

  def test_hebrew_template_distinguishes_gendered_forms
    template = VerbLanguageTemplates.fetch!('he')

    assert_includes template[:fields].map { |field| field[:key] }, 'present_feminine_singular'
    assert_includes template[:fields].map { |field| field[:key] }, 'past_masculine_singular'
  end

  def test_unknown_language_returns_nil_or_raises
    assert_nil VerbLanguageTemplates.fetch('xx')
    refute VerbLanguageTemplates.supported?('xx')
    assert_raises(ArgumentError) { VerbLanguageTemplates.fetch!('xx') }
  end
end
