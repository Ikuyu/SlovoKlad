# frozen_string_literal: true

require 'minitest/autorun'

require 'fileutils'
require 'json'
require 'tmpdir'
require_relative '../models/sourced_verb_meaning_lookup'

class SourcedVerbMeaningLookupTest < Minitest::Test
  class Fallback
    attr_reader :requests

    def initialize
      @requests = []
    end

    def lookup_many(requests)
      @requests.concat(requests)
      requests.map { |request| { meaning: "fallback #{request[:lemma]}", source_ids: ['fallback-source'] } }
    end

    def sources_for(ids)
      Array(ids).include?('fallback-source') ? [{ 'id' => 'fallback-source' }] : []
    end
  end

  def setup
    @directory = Dir.mktmpdir
    @fallback = Fallback.new
    @source = {
      'id' => 'sample-dictionary',
      'name' => 'Sample multilingual dictionary',
      'url' => 'https://example.test/dictionary'
    }
    File.write(
      File.join(@directory, 'ru-nl-research.json'),
      JSON.generate(
        'source_language' => 'ru',
        'target_language' => 'nl',
        'sources' => [@source],
        'entries' => [
          {
            'infinitive' => 'есть',
            'meanings' => ['eten'],
            'source_ids' => ['sample-dictionary']
          }
        ]
      )
    )
  end

  def teardown
    FileUtils.remove_entry(@directory)
  end

  def test_uses_existing_source_data_without_calling_translation_provider
    lookup = SourcedVerbMeaningLookup.new(fallback_lookup: @fallback, data_directory: @directory)

    results = lookup.lookup_many([
      { language: 'ru', lemma: 'есть', target_language: 'nl' }
    ])

    assert_equal [{ meaning: 'eten', source_ids: ['sample-dictionary'] }], results
    assert_empty @fallback.requests
    assert_equal [@source], lookup.sources_for(['sample-dictionary'])
  end

  def test_sends_only_missing_pair_entries_to_fallback_and_preserves_order
    lookup = SourcedVerbMeaningLookup.new(fallback_lookup: @fallback, data_directory: @directory)

    results = lookup.lookup_many([
      { language: 'ru', lemma: 'есть', target_language: 'nl' },
      { language: 'ru', lemma: 'говорить', target_language: 'nl' }
    ])

    assert_equal 'eten', results[0][:meaning]
    assert_equal 'fallback говорить', results[1][:meaning]
    assert_equal ['говорить'], @fallback.requests.map { |request| request[:lemma] }
  end

  def test_supports_other_language_pairs_with_the_same_data_schema
    File.write(
      File.join(@directory, 'fr-en-research.json'),
      JSON.generate(
        'source_language' => 'fr',
        'target_language' => 'en',
        'sources' => [@source],
        'entries' => [
          {
            'infinitive' => 'parler',
            'meanings' => ['speak'],
            'source_ids' => ['sample-dictionary']
          }
        ]
      )
    )
    lookup = SourcedVerbMeaningLookup.new(fallback_lookup: @fallback, data_directory: @directory)

    result = lookup.lookup(language: 'fr', lemma: 'parler', target_language: 'en')

    assert_equal 'speak', result[:meaning]
    assert_empty @fallback.requests
  end
end
