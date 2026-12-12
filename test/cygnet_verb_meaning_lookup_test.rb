# frozen_string_literal: true

require 'json'
require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require_relative '../models/cygnet_verb_meaning_lookup'

class CygnetVerbMeaningLookupTest < Minitest::Test
  def setup
    @directory = Dir.mktmpdir('cygnet-meaning-lookup')
    document = {
      'language' => 'ru',
      'meaning_language' => 'nl',
      'meaning_lookup' => { 'provider' => 'Cygnet' },
      'sources' => [
        { 'id' => 'cygnet-odwn-nl', 'name' => 'Open Dutch WordNet' },
        { 'id' => 'curated-russian', 'name' => 'Curated Russian verbs' }
      ],
      'verbs' => [
        {
          'infinitive' => 'быть',
          'meanings' => { 'en' => 'to be', 'nl' => 'zijn; wezen' },
          'source_ids' => %w[curated-russian cygnet-odwn-nl]
        },
        {
          'infinitive' => 'хотеть',
          'meanings' => { 'nl' => '' },
          'source_ids' => ['curated-russian']
        },
        {
          'infinitive' => 'говорить',
          'meanings' => { 'nl' => 'spreken' },
          'source_ids' => ['curated-russian']
        }
      ]
    }
    File.write(File.join(@directory, 'ru.json'), JSON.generate(document), encoding: 'UTF-8')
    @lookup = CygnetVerbMeaningLookup.new(data_dir: @directory)
  end

  def teardown
    FileUtils.remove_entry(@directory)
  end

  def test_returns_cygnet_verified_lemma_and_keeps_alternatives
    result = @lookup.lookup(language: 'RU', lemma: 'БЫТЬ', target_language: 'nl')

    assert_equal 'zijn; wezen', result[:meaning]
    assert_equal ['cygnet-odwn-nl'], result[:source_ids]
  end

  def test_does_not_fill_empty_or_unverified_meanings
    assert_nil @lookup.lookup(language: 'ru', lemma: 'хотеть', target_language: 'nl')
    assert_nil @lookup.lookup(language: 'ru', lemma: 'говорить', target_language: 'nl')
  end

  def test_ignores_curated_glosses_in_other_target_languages
    assert_nil @lookup.lookup(language: 'ru', lemma: 'быть', target_language: 'en')
  end

  def test_exposes_source_metadata_for_a_verified_match
    result = @lookup.lookup(language: 'ru', lemma: 'быть', target_language: 'nl')

    assert_equal [{ 'id' => 'cygnet-odwn-nl', 'name' => 'Open Dutch WordNet' }],
                 @lookup.sources_for(result[:source_ids])
  end

  def test_reads_real_packaged_cygnet_verb_mappings
    lookup = CygnetVerbMeaningLookup.new

    assert_equal 'zijn', lookup.lookup(language: 'en', lemma: 'be', target_language: 'nl')[:meaning]
    assert_equal 'zijn', lookup.lookup(language: 'de', lemma: 'sein', target_language: 'nl')[:meaning]
    assert_includes lookup.lookup(language: 'ru', lemma: 'быть', target_language: 'nl')[:meaning].split('; '), 'zijn'
    assert_nil lookup.lookup(language: 'he', lemma: 'להיות', target_language: 'nl')
  end

  def test_normalizes_combining_diacritics_for_lemma_matching
    document = {
      'language' => 'fr',
      'meaning_language' => 'nl',
      'meaning_lookup' => { 'provider' => 'Cygnet' },
      'sources' => [{ 'id' => 'cygnet-fr', 'name' => 'French WordNet' }],
      'verbs' => [{
        'infinitive' => 'écrire',
        'meanings' => { 'nl' => 'schrijven' },
        'source_ids' => ['cygnet-fr']
      }]
    }
    File.write(File.join(@directory, 'fr.json'), JSON.generate(document), encoding: 'UTF-8')
    lookup = CygnetVerbMeaningLookup.new(data_dir: @directory)

    assert_equal 'schrijven',
                 lookup.lookup(language: 'fr', lemma: "E\u0301CRIRE", target_language: 'nl')[:meaning]
  end
end
