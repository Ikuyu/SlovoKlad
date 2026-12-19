# frozen_string_literal: true

require 'minitest/autorun'
require 'sqlite3'
require 'tmpdir'
require_relative '../models/cygnet_verb_meaning_lookup'

class CygnetVerbMeaningLookupTest < Minitest::Test
  def with_database
    Dir.mktmpdir('slovoklad-cygnet') do |directory|
      path = File.join(directory, 'cygnet.db')
      db = SQLite3::Database.new(path)
      db.execute_batch(<<~SQL)
        CREATE TABLE languages (rowid INTEGER PRIMARY KEY, code TEXT);
        CREATE TABLE entries (rowid INTEGER PRIMARY KEY, language_rowid INTEGER, pos TEXT);
        CREATE TABLE forms (rowid INTEGER PRIMARY KEY, entry_rowid INTEGER, form TEXT, normalized_form TEXT, rank INTEGER);
        CREATE TABLE synsets (rowid INTEGER PRIMARY KEY, pos TEXT, ili TEXT);
        CREATE TABLE senses (rowid INTEGER PRIMARY KEY, entry_rowid INTEGER, synset_rowid INTEGER);
      SQL
      db.execute("INSERT INTO languages VALUES (1, 'en'), (2, 'nl')")
      db.execute("INSERT INTO entries VALUES (1, 1, 'VERB'), (2, 2, 'VERB'), (3, 2, 'NOUN'), (4, 2, 'NOUN')")
      db.execute("INSERT INTO forms VALUES (1, 1, 'eat', 'eat', 0), (2, 2, 'eten', 'eten', 0), (3, 3, 'voeden', 'voeden', 0), (4, 4, 'maaltijd', 'maaltijd', 0)")
      db.execute("INSERT INTO synsets VALUES (1, 'VERB', 'i123'), (2, 'NOUN', 'i456')")
      db.execute("INSERT INTO senses VALUES (1, 1, 1), (2, 2, 1), (3, 1, 2), (4, 4, 2)")
      db.close

      lookup = CygnetVerbMeaningLookup.new(database_path: path)
      yield lookup
    end
  end

  def test_returns_only_target_verbs_from_a_shared_verb_synset
    with_database do |lookup|
      result = lookup.lookup(language: 'en', lemma: 'eat', target_language: 'nl')

      assert_equal 'eten', result[:meaning]
      assert_equal [CygnetVerbMeaningLookup::SOURCE_ID], result[:source_ids]
      assert_equal [CygnetVerbMeaningLookup::SOURCE], lookup.sources_for(result[:source_ids])
    ensure
      lookup.close
    end
  end

  def test_returns_a_clear_miss_when_no_verb_synset_is_shared
    with_database do |lookup|
      result = lookup.lookup(language: 'en', lemma: 'eat', target_language: 'fr')

      assert_nil result[:meaning]
      assert_match(/No target-language verb/, result[:error])
    ensure
      lookup.close
    end
  end
end
