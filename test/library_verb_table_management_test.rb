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

  def test_language_lookup_returns_matching_tables
    first = @library.create_verb_table(language: 'ru', name: 'Travel')
    @library.create_verb_table(language: 'en', name: 'English')

    assert_equal [first], @library.verb_tables_for_language('Ru')
  end

  def test_create_verb_table_rejects_invalid_iso_language_codes
    ['x', 'eng', 'zz', 'n1', 'en-US'].each do |code|
      assert_raises(ArgumentError) do
        @library.create_verb_table(language: code, custom: true, form_columns: ['Now'])
      end
    end
    assert_empty @library.verb_tables
  end

  def test_custom_table_accepts_valid_iso_language_without_builtin_template
    table = @library.create_verb_table(language: ' AF ', custom: true, form_columns: ['Now'])

    assert_equal 'af', table.language
    assert table.custom
  end

  def test_create_verb_table_rejects_empty_language
    assert_raises(ArgumentError) do
      @library.create_verb_table(language: ' ', custom: true, form_columns: ['Now'])
    end
    assert_empty @library.verb_tables
  end

  def test_custom_tables_must_have_unique_language_codes
    first = @library.create_verb_table(language: 'af', custom: true, form_columns: ['Now'])
    assert_raises(ArgumentError) do
      @library.create_verb_table(language: ' AF ', custom: true, form_columns: ['Past'])
    end
    assert_raises(ArgumentError) do
      @library.create_verb_table(language: 'af')
    end
    assert first.custom
    assert_same first, @library.selected_verb_table
    assert_equal [first], @library.verb_tables_for_language('af')
  end

  def test_language_lookup_is_empty_for_unknown_language
    @library.create_verb_table(language: 'en', name: 'English')

    assert_empty @library.verb_tables_for_language('fr')
  end
end
