# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/verb_table'

class VerbTableMeaningLanguagePopupTest < Minitest::Test
  def test_popup_language_resolution_uses_table_meaning_language
    table = VerbTable.new(language: 'it', meaning_language: 'nl')
    verb = Verb.new(
      infinitive: 'aspettare',
      meanings: { 'nl' => 'wachten', 'en' => 'to wait' }
    )

    locale = table.effective_meaning_language('en')
    assert_equal 'nl', locale
    assert_equal 'wachten', verb.meaning_for(locale)
  end

  def test_legacy_table_uses_ui_language_as_fallback
    table = VerbTable.new(language: 'it')
    assert_equal 'de', table.effective_meaning_language('de')
  end
end
