# frozen_string_literal: true

require 'minitest/autorun'

# These tests exercise Library's in-memory verb-table management only.
$LOADED_FEATURES << 'zip.rb'
$LOADED_FEATURES << 'sqlite3.rb'
require_relative '../models/library'

class LibraryVerbTableManagementTest < Minitest::Test
  def setup
    @library = Library.new([])
  end

  def test_create_verb_table_normalizes_language_and_selects_it
    table = @library.create_verb_table(language: ' DE ', name: 'Core verbs')

    assert_equal 'de', table.language
    assert_equal 'Core verbs', table.name
    assert_same table, @library.selected_verb_table
  end

  def test_language_lookup_returns_all_matching_tables
    first = @library.create_verb_table(language: 'ru', name: 'Travel')
    second = @library.create_verb_table(language: ' RU ', name: 'Work', select: false)
    @library.create_verb_table(language: 'en', name: 'English')

    assert_equal [first, second], @library.verb_tables_for_language('Ru')
  end

  def test_create_verb_table_rejects_empty_language_and_name
    assert_raises(ArgumentError) do
      @library.create_verb_table(language: ' ', name: 'Travel')
    end
    assert_raises(ArgumentError) do
      @library.create_verb_table(language: 'ru', name: ' ')
    end
    assert_empty @library.verb_tables
  end

  def test_custom_tables_can_share_a_language_and_are_selected_immediately
    first = @library.create_verb_table(language: 'xx', custom: true, form_columns: ['Now'])
    second = @library.create_verb_table(language: 'xx', custom: true, form_columns: ['Past'])

    assert first.custom
    assert second.custom
    refute_same first, second
    assert_same second, @library.selected_verb_table
    assert_equal [first, second], @library.verb_tables_for_language('xx')
  end

  def test_language_lookup_is_empty_for_unknown_language
    @library.create_verb_table(language: 'en', name: 'English')

    assert_empty @library.verb_tables_for_language('fr')
  end
end
