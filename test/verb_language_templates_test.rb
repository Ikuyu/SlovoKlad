# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../config/verb_language_templates'

class VerbLanguageTemplatesTest < Minitest::Test
  def test_exposes_the_initial_supported_languages
    assert_equal %w[en de ru], VerbLanguageTemplates.supported_languages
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

    assert_equal %w[praeteritum partizip_ii], template[:fields].map { |field| field[:key] }
    assert_equal ['Präteritum', 'Partizip II'], template[:fields].map { |field| field[:label] }
  end

  def test_russian_template_distinguishes_aspect_and_applicable_reference_forms
    template = VerbLanguageTemplates.fetch!('ru')
    fields = template[:fields].to_h { |field| [field[:key], field] }

    assert_equal %w[несовершенный совершенный], fields['aspect'][:options]
    assert_equal 'несовершенный', fields['present_first_person_singular'].dig(:applies_when, 'aspect')
    assert_equal 'совершенный', fields['future_first_person_singular'].dig(:applies_when, 'aspect')
  end

  def test_unknown_language_returns_nil_or_raises
    assert_nil VerbLanguageTemplates.fetch('fr')
    refute VerbLanguageTemplates.supported?('fr')
    assert_raises(ArgumentError) { VerbLanguageTemplates.fetch!('fr') }
  end
end
