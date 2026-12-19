# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/verb_table_meaning_fill_service'
require_relative '../models/verb_table'

class VerbTableMeaningFillServiceTest < Minitest::Test
  class Detector
    attr_reader :terms

    def detect_language(terms:)
      @terms = terms
      'nl'
    end
  end

  class Lookup
    attr_reader :requests

    def initialize
      @requests = []
    end

    def lookup_many(requests)
      @requests = requests
      requests.map { |request| { meaning: "betekenis #{request[:lemma]}", source_ids: ['test-source'] } }
    end

    def sources_for(_ids)
      [{ 'id' => 'test-source' }]
    end
  end

  def build_table(verbs)
    VerbTable.new(language: 'en', verbs: verbs, sources: [])
  end


  def test_fill_many_uses_the_same_lookup_for_multiple_tables_and_aggregates_counts
    first = build_table([Verb.new(infinitive: 'go')])
    second = VerbTable.new(language: 'de', verbs: [Verb.new(infinitive: 'gehen')], sources: [])
    lookup = Lookup.new

    stats = VerbTableMeaningFillService.new(language_detector: Detector.new, lookup: lookup)
                                       .fill_many([first, second], target_language: 'nl')

    assert_equal 2, stats[:filled]
    assert_equal 0, stats[:failed]
    assert_equal 'betekenis go', first.verbs.first.meaning_for('nl')
    assert_equal 'betekenis gehen', second.verbs.first.meaning_for('nl')
  end

  def test_detects_language_from_five_existing_meanings_and_fills_only_missing_entries
    verbs = 5.times.map do |index|
      Verb.new(infinitive: "verb#{index}", meaning: "betekenis#{index}")
    end
    verbs << Verb.new(infinitive: 'missing')
    table = build_table(verbs)
    detector = Detector.new
    lookup = Lookup.new

    stats = VerbTableMeaningFillService.new(language_detector: detector, lookup: lookup).fill(table)

    assert_equal 5, detector.terms.length
    assert_equal 1, stats[:filled]
    assert_equal 'nl', table.meaning_language
    assert_equal 'betekenis missing', verbs.last.meaning_for('nl')
    assert_equal 1, table.sources.length
  end

  def test_uses_sourced_russian_dutch_meaning_before_any_translation_provider
    verb = Verb.new(infinitive: 'есть')
    table = VerbTable.new(language: 'ru', verbs: [verb], sources: [])

    stats = VerbTableMeaningFillService.new(language_detector: Detector.new)
                                       .fill(table, target_language: 'nl')

    assert_equal 1, stats[:filled]
    assert_equal 'eten', verb.meaning_for('nl')
    assert_includes verb.source_ids, 'koko-100-russian-verbs'
    assert table.sources.any? { |source| source['id'] == 'koko-100-russian-verbs' }
  end

  def test_does_not_detect_language_with_fewer_than_five_meanings
    table = build_table([Verb.new(infinitive: 'go', meaning: 'gaan')])
    detector = Detector.new
    lookup = Lookup.new

    stats = VerbTableMeaningFillService.new(language_detector: detector, lookup: lookup).fill(table)

    assert_equal true, stats[:language_undetermined]
    assert_empty lookup.requests
    assert_nil detector.terms
  end

  def test_uses_explicit_language_without_automatic_detection
    table = build_table([Verb.new(infinitive: 'go')])
    detector = Detector.new
    lookup = Lookup.new

    stats = VerbTableMeaningFillService.new(language_detector: detector, lookup: lookup)
                                       .fill(table, target_language: 'fr')

    assert_equal 1, stats[:filled]
    assert_nil detector.terms
    assert_equal 'fr', table.meaning_language
  end

  def test_reports_nothing_to_do_when_all_meanings_are_already_filled
    verb = Verb.new(infinitive: 'go', meanings: { 'nl' => 'gaan' })
    table = build_table([verb])
    lookup = Lookup.new

    stats = VerbTableMeaningFillService.new(language_detector: Detector.new, lookup: lookup)
                                       .fill(table, target_language: 'nl')

    assert_equal true, stats[:nothing_to_do]
    assert_equal 1, stats[:skipped]
    assert_empty lookup.requests
  end

  def test_never_overwrites_an_existing_meaning
    verb = Verb.new(infinitive: 'go', meanings: { 'nl' => 'gaan' })
    table = build_table([verb])
    lookup = Lookup.new

    stats = VerbTableMeaningFillService.new(language_detector: Detector.new, lookup: lookup)
                                       .fill(table, target_language: 'nl')

    assert_equal 1, stats[:skipped]
    assert_empty lookup.requests
    assert_equal 'gaan', verb.meaning_for('nl')
  end

  def test_replaces_existing_meanings_when_requested
    verb = Verb.new(infinitive: 'go', meanings: { 'nl' => 'gaan' })
    table = build_table([verb])
    lookup = Lookup.new

    stats = VerbTableMeaningFillService.new(language_detector: Detector.new, lookup: lookup)
                                       .fill(table, target_language: 'nl', replace_existing: true)

    assert_equal 1, stats[:filled]
    assert_equal 0, stats[:skipped]
    assert_equal 'betekenis go', verb.meaning_for('nl')
    assert_equal true, stats[:replace_existing]
  end

  def test_factory_bypasses_curated_pair_data_for_full_refresh
    fallback = Object.new
    CygnetVerbMeaningLookup.stub(:new, fallback) do
      direct = VerbMeaningLookupFactory.build(strategy: 'cygnet', include_sourced_data: false)
      wrapped = VerbMeaningLookupFactory.build(strategy: 'cygnet', include_sourced_data: true)

      assert_same fallback, direct
      assert_instance_of SourcedVerbMeaningLookup, wrapped
    end
  end
end
