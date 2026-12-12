# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/verb_table'
require_relative '../controllers/concerns/table_input_handler'

class VerbTableMeaningLanguagePopupTest < Minitest::Test
  def setup
    @handler = Object.new.extend(TableInputHandler)
  end

  def test_popup_uses_the_table_meaning_language_instead_of_ui_language
    table = VerbTable.new(language: 'it', meaning_language: 'nl')
    verb = Verb.new(
      infinitive: 'aspettare',
      meanings: { 'nl' => 'wachten', 'en' => 'to wait' }
    )

    locale = @handler.send(:verb_meaning_language, table)
    assert_equal 'nl', locale
    assert_equal 'wachten', verb.meaning_for(locale)
  end
end
