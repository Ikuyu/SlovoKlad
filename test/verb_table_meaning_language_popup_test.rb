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

    assert_equal 'nl', @handler.send(:verb_meaning_language, table)
    assert_equal 'wachten', verb.meaning_for(@handler.send(:verb_meaning_language, table))
  end

  def test_legacy_table_falls_back_to_the_current_ui_language
    settings = Struct.new(:language).new('de')
    app_config = Module.new
    app_config.define_singleton_method(:settings) { settings }
    Object.const_set(:AppConfig, app_config) unless Object.const_defined?(:AppConfig)

    table = VerbTable.new(language: 'it')
    assert_equal 'de', @handler.send(:verb_meaning_language, table)
  ensure
    Object.send(:remove_const, :AppConfig) if defined?(app_config) && Object.const_defined?(:AppConfig) && !Object.const_defined?(:AppConfig, false)
  end
end
