# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'tmpdir'
require 'fileutils'
require_relative '../models/google_translate_verb_meaning_lookup'
require_relative '../scripts/check_verb_meaning_coverage'

class GoogleTranslateVerbMeaningLookupTest < Minitest::Test
  class AcceptLemma
    attr_reader :checked

    def initialize(accepted: true)
      @accepted = accepted
      @checked = []
    end

    def usual_verb_lemma?(language:, candidate:)
      @checked << [language, candidate]
      @accepted
    end
  end

  def fallback_stub(result = { error: 'MyMemory quota exhausted.', retryable: true })
    provider = Object.new
    provider.define_singleton_method(:translate_only) { |**_args| result }
    provider
  end

  def setup
    @directory = Dir.mktmpdir('google-translate-lookup')
    @validator = AcceptLemma.new
    @lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: @validator,
      cache_path: File.join(@directory, 'cache.json'),
      fallback_provider: fallback_stub
    )
    @lookup.define_singleton_method(:translate) do |_source_language, source_text, _target_language|
      "translation of #{source_text}"
    end
    @lookup.define_singleton_method(:translate_batch) do |source_language, source_texts, target_language|
      source_texts.map { |source_text| translate(source_language, source_text, target_language) }
    end
  end

  def teardown
    FileUtils.remove_entry(@directory)
  end


  def test_first_step_validator_defers_lexical_checks
    result = VerbMeaningCoverage::DeferredValidator.new.resolve_verb_lemmas(
      language: 'nl',
      candidates: %w[werken gaan]
    )

    assert_instance_of LexicalValidationPartialResult, result
    assert_empty result
    assert_match(/validation deferred/, result.retryable_error)
  end

  def test_reads_cached_candidates_without_calling_translation_provider
    @lookup.lookup_many([
      { language: 'en', lemma: 'work', target_language: 'nl' },
      { language: 'en', lemma: 'play', target_language: 'nl' }
    ])
    cached = GoogleTranslateVerbMeaningLookup.new(
      validator: Object.new,
      cache_path: File.join(@directory, 'cache.json'),
      fallback_provider: fallback_stub
    )
    cached.define_singleton_method(:translate) do |_source, _text, _target|
      raise 'translation provider must not be called'
    end

    details = cached.cached_translation_details(
      language: 'en',
      lemma: 'work',
      target_language: 'nl'
    )

    assert_equal 'translation of work', details[:candidate]
    assert_equal ['translation of work'], details[:candidates]
  end

  def test_translates_general_text_without_verb_lemma_validation
    results = @lookup.translate_texts([
      { language: 'en', text: 'book', target_language: 'nl' },
      { language: 'en', text: 'beautiful', target_language: 'nl' }
    ])

    assert_equal ['translation of book', 'translation of beautiful'], results.map { |result| result[:meaning] }
    assert_empty @validator.checked
    assert_equal ['google-translate-web-endpoint'], results.first[:source_ids]
  end

  def test_uses_exact_source_form_and_checks_target_lemma
    result = @lookup.lookup(language: 'he', lemma: 'הוא כתב', target_language: 'nl')

    assert_equal 'translation of הוא כתב', result[:meaning]
    assert_equal [['nl', 'translation of הוא כתב']], @validator.checked
    assert_equal %w[google-translate-web-endpoint wikidata-verb-lemmas], result[:source_ids]
  end

  def test_rejects_candidate_not_confirmed_as_target_verb_lemma
    validator = AcceptLemma.new(accepted: false)
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'rejected.json'),
      fallback_provider: fallback_stub
    )
    lookup.define_singleton_method(:translate) { |_source, _text, _target| 'he goes' }

    assert_nil lookup.lookup(language: 'en', lemma: 'goes', target_language: 'nl')
    assert_match(/not confirmed/, lookup.last_error)
    assert_equal 'he goes', lookup.last_translation
  end

  def test_tries_mymemory_when_batched_google_candidate_is_not_a_target_verb
    validator = Object.new
    validator.define_singleton_method(:resolve_verb_lemmas) do |language:, candidates:|
      candidates.each_with_object({}) do |candidate, confirmed|
        if %w[dricka äta].include?(candidate)
          confirmed[candidate] = { lemma: candidate, source_ids: ['wiktionary-verb-lemmas'] }
        end
      end
    end
    fallback_calls = []
    fallback = Object.new
    fallback.define_singleton_method(:translate_only) do |language:, lemma:, target_language:|
      fallback_calls << [language, lemma, target_language]
      { candidate: 'dricka', source_id: 'mymemory-translation-api' }
    end
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'invalid-google-fallback.json'),
      fallback_provider: fallback
    )
    lookup.define_singleton_method(:translate_batch) do |_source, source_texts, _target|
      source_texts.map { |text| text == 'drink' ? 'dryck' : 'äta' }
    end

    results = lookup.lookup_many([
      { language: 'en', lemma: 'drink', target_language: 'sv' },
      { language: 'en', lemma: 'eat', target_language: 'sv' }
    ])

    assert_equal %w[dricka äta], results.map { |result| result[:meaning] }
    assert_equal [['en', 'drink', 'sv']], fallback_calls
    assert_includes results.first[:source_ids], 'mymemory-translation-api'
    refute_includes results.last[:source_ids], 'mymemory-translation-api'
  end

  def test_stops_requests_after_provider_is_marked_blocked
    calls = 0
    @lookup.define_singleton_method(:translate) do |_source, _text, _target|
      calls += 1
      @provider_blocked = true
      @last_error = 'HTTP 429'
      nil
    end

    assert_nil @lookup.lookup(language: 'en', lemma: 'go', target_language: 'nl')
    assert @lookup.provider_blocked?
    assert_nil @lookup.lookup(language: 'en', lemma: 'come', target_language: 'nl')
    assert_equal 1, calls
    assert_match(/MyMemory quota exhausted/, @lookup.last_error)
  end

  def test_reports_temporary_wikidata_failure_as_retryable_not_as_rejection
    validator = Object.new
    validator.define_singleton_method(:usual_verb_lemma?) do |language:, candidate:|
      raise WikidataTemporaryError, "Wikidata is temporarily unavailable (HTTP 502). Retry this word later."
    end
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'temporary-failure.json'),
      fallback_provider: fallback_stub
    )
    lookup.define_singleton_method(:translate) { |_source, _text, _target| 'zien' }

    assert_nil lookup.lookup(language: 'he', lemma: 'לראות', target_language: 'nl')
    assert_match(/temporarily unavailable.*Retry this word later/, lookup.last_error)
    assert_equal 'zien', lookup.last_translation
    refute File.exist?(File.join(@directory, 'temporary-failure.json'))
  end

  def test_exposes_translation_and_lexical_validation_sources
    ids = %w[google-translate-web-endpoint mymemory-translation-api wikidata-verb-lemmas wiktionary-verb-lemmas]
    assert_equal ids, @lookup.sources_for(ids).map { |source| source['id'] }
  end


  def test_parses_google_json_and_sends_exact_form_and_language_codes
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      '[[["to work","arbeiten",null,null,1]],[["verb",["werken","arbeiden"]]],"de"]'
    end
    fake_http = Object.new
    captured_request = nil
    fake_http.define_singleton_method(:request) do |request|
      captured_request = request
      response
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      lookup = GoogleTranslateVerbMeaningLookup.new(
        validator: AcceptLemma.new,
        cache_path: File.join(@directory, 'http-cache.json')
      )
      translated = lookup.send(:translate, 'de', 'arbeiten', 'nl')

      assert_equal 'werken', translated
      query = URI.decode_www_form(URI(captured_request.path).query).to_h
      assert_equal 'gtx', query['client']
      assert_equal 'de', query['sl']
      assert_equal 'nl', query['tl']
      assert_equal 'arbeiten', query['q']
      assert_equal %w[t bd], URI.decode_www_form(URI(captured_request.path).query).select { |key, _| key == 'dt' }.map(&:last)
    end
  end

  def test_cloud_translation_api_sends_batched_post_and_reads_translations
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      '{"data":{"translations":[{"translatedText":"werken"},{"translatedText":"gaan"}]}}'
    end
    fake_http = Object.new
    captured_request = nil
    fake_http.define_singleton_method(:request) do |request|
      captured_request = request
      response
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      lookup = GoogleTranslateVerbMeaningLookup.new(
        provider: :cloud_api,
        api_key: 'test-key',
        validator: AcceptLemma.new,
        cache_path: File.join(@directory, 'cloud-api-cache.json')
      )
      translated = lookup.send(:translate_batch, 'en', %w[work go], 'nl')

      assert_equal %w[werken gaan], translated
      assert_equal 'POST', captured_request.method
      assert_equal 'test-key', URI.decode_www_form(URI(captured_request.path).query).to_h['key']
      payload = JSON.parse(captured_request.body)
      assert_equal %w[work go], payload['q']
      assert_equal 'en', payload['source']
      assert_equal 'nl', payload['target']
    end
  end

  def test_prefers_verb_dictionary_translation_over_default_noun_translation
    document = [
      [['dryck', 'drink', nil, nil, 1]],
      [['noun', ['dryck', 'drycker']], ['verb', ['dricka', 'inta']]],
      'en'
    ]
    assert_equal 'dricka', @lookup.send(:extract_verb_dictionary_translation, document)
  end

  def test_prefers_later_google_dictionary_candidate_when_it_is_the_confirmed_verb
    validator = AcceptLemma.new(accepted: false)
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'alternative-verb.json'),
      fallback_provider: fallback_stub
    )
    document = [
      [['dryck', 'drink', nil, nil, 1]],
      [['verb', ['dryck', 'dricka', 'inta']]],
      'en'
    ]

    translation = lookup.send(:extract_verb_dictionary_translation, document)
    assert_equal 'dryck', translation
    assert_equal %w[dryck dricka inta], translation.alternatives
    assert_empty validator.checked
  end

  def test_batch_parser_checks_all_google_verb_dictionary_alternatives
    validator = AcceptLemma.new(accepted: false)
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'batch-alternative-verb.json'),
      fallback_provider: fallback_stub
    )
    document = {
      'sentences' => [{ 'trans' => 'dryck', 'orig' => 'drink' }],
      'dict' => [{ 'pos' => 'verb', 'base_form' => 'drink', 'terms' => ['dryck', 'dricka', 'inta'] }]
    }

    translations = lookup.send(:parse_batch_translations, document, ['drink'], 'sv')
    assert_equal ['dryck'], translations
    assert_equal %w[dryck dricka inta], translations.first.alternatives
    assert_empty validator.checked
  end

  def test_collects_and_caches_all_terms_from_matching_google_verb_entries
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: AcceptLemma.new,
      cache_path: File.join(@directory, 'all-alternatives.json'),
      fallback_provider: fallback_stub
    )
    document = {
      'sentences' => [{ 'trans' => 'dryck', 'orig' => 'drink' }],
      'dict' => [
        { 'pos' => 'verb', 'base_form' => 'drink', 'terms' => ['dryck', 'dricka'] },
        { 'pos' => 'verb', 'base_form' => 'drink', 'terms' => ['inta'] }
      ]
    }

    translation = lookup.send(:parse_batch_translations, document, ['drink'], 'sv', 'en').first
    assert_equal 'dryck', translation
    assert_equal %w[dryck dricka inta], translation.alternatives

    translation_key = lookup.send(
      :cache_key, 'translation', 'endpoint', GoogleTranslateVerbMeaningLookup::BATCH_ENDPOINT,
      'en', 'drink', 'sv'
    )
    lookup.send(:cache_set, translation_key, translation)
    lookup.send(:save_cache)

    reloaded = GoogleTranslateVerbMeaningLookup.new(
      validator: AcceptLemma.new,
      cache_path: File.join(@directory, 'all-alternatives.json'),
      fallback_provider: fallback_stub
    )
    assert_equal %w[dryck dricka inta], reloaded.send(:cached_translation_candidates, 'en', 'drink', 'sv')
  end

  def test_uses_default_translation_when_google_has_no_verb_dictionary_entry
    document = [[['dryck', 'drink', nil, nil, 1]], [['noun', ['dryck']]], 'en']
    assert_nil @lookup.send(:extract_verb_dictionary_translation, document)
  end

  def test_lookup_many_uses_one_batched_lexical_validation
    validator = Object.new
    checked_batches = []
    validator.define_singleton_method(:usual_verb_lemmas?) do |language:, candidates:|
      checked_batches << [language, candidates]
      candidates.to_h { |candidate| [candidate, candidate != 'noun'] }
    end
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'batch-cache.json'),
      fallback_provider: fallback_stub
    )
    lookup.define_singleton_method(:translate_batch) do |_source, source_texts, _target|
      source_texts.map { |source_text| { 'one' => 'werkwoord', 'two' => 'noun' }.fetch(source_text) }
    end

    results = lookup.lookup_many([
      { language: 'en', lemma: 'one', target_language: 'nl' },
      { language: 'en', lemma: 'two', target_language: 'nl' }
    ])

    assert_equal 'werkwoord', results[0][:meaning]
    assert_nil results[1][:meaning]
    assert_equal 'noun', results[1][:candidate]
    assert_equal true, results[1][:retryable]
    assert_match(/MyMemory quota exhausted/, results[1][:error])
    assert_equal [['nl', %w[werkwoord noun]]], checked_batches
  end


  def test_defers_mymemory_when_lexical_validation_is_temporarily_unavailable
    validator = Object.new
    validator.define_singleton_method(:resolve_verb_lemmas) do |language:, candidates:|
      LexicalValidationPartialResult.new(
        {},
        retryable_error: 'DBnary HTTP 500; Wiktionary HTTP 429'
      )
    end
    fallback_calls = []
    fallback = Object.new
    fallback.define_singleton_method(:translate_only) do |**args|
      fallback_calls << args
      { candidate: 'drinken', source_id: 'mymemory-translation-api' }
    end
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'deferred-fallback.json'),
      fallback_provider: fallback
    )
    # A single-item lookup bypasses pretranslate_batches and calls translate.
    lookup.define_singleton_method(:translate) do |_source, _text, _target|
      'drank'
    end

    result = lookup.lookup_many([
      { language: 'en', lemma: 'drink', target_language: 'nl' }
    ]).first

    assert_empty fallback_calls
    assert_equal 'drank', result[:candidate]
    assert_equal true, result[:retryable]
    assert_match(/DBnary HTTP 500; Wiktionary HTTP 429/, result[:error])
  end

  def test_lookup_many_selects_a_later_confirmed_google_verb_alternative
    validator = Object.new
    checked_batches = []
    validator.define_singleton_method(:resolve_verb_lemmas) do |language:, candidates:|
      checked_batches << [language, candidates]
      candidates.each_with_object({}) do |candidate, confirmed|
        confirmed[candidate] = { lemma: candidate, source_ids: ['wiktionary-verb-lemmas'] } if candidate == 'dricka'
      end
    end
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'later-confirmed-alternative.json'),
      fallback_provider: fallback_stub
    )
    lookup.define_singleton_method(:translate) do |_source, _text, _target|
      GoogleVerbCandidates.new('dryck', %w[dryck dricka inta])
    end

    result = lookup.lookup(language: 'en', lemma: 'drink', target_language: 'sv')

    assert_equal 'dricka', result[:meaning]
    assert_equal [['sv', %w[dryck dricka inta]]], checked_batches
    assert_includes result[:source_ids], 'wiktionary-verb-lemmas'
  end

  def test_lookup_many_reports_progress_for_each_completed_translation
    progress = []
    results = @lookup.lookup_many([
      { language: 'en', lemma: 'one', target_language: 'nl' },
      { language: 'en', lemma: 'two', target_language: 'nl' },
      { language: 'en', lemma: 'three', target_language: 'nl' }
    ], on_progress: ->(completed, total) { progress << [completed, total] })

    assert_equal 3, results.length
    assert_equal [[1, 3], [2, 3], [3, 3]], progress.sort
  end

  def test_default_concurrency_is_one_to_avoid_provider_request_bursts
    assert_equal 1, GoogleTranslateVerbMeaningLookup::DEFAULT_CONCURRENCY
    assert_operator GoogleTranslateVerbMeaningLookup::MIN_REQUEST_INTERVAL, :>, 0
  end


  def test_batch_endpoint_sends_repeated_q_parameters_and_maps_results
    response = Net::HTTPOK.allocate
    response.define_singleton_method(:body) do
      '{"sentences":[{"trans":"dricka","orig":"drink"},{"trans":"arbeta","orig":"work"}],"dict":[{"pos":"verb","base_form":"drink","terms":["dricka"]},{"pos":"verb","base_form":"work","terms":["arbeta"]}]}'
    end
    fake_http = Object.new
    captured_request = nil
    fake_http.define_singleton_method(:request) do |request|
      captured_request = request
      response
    end

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      lookup = GoogleTranslateVerbMeaningLookup.new(
        validator: AcceptLemma.new,
        cache_path: File.join(@directory, 'batch-http-cache.json')
      )
      translated = lookup.send(:translate_batch, 'en', %w[drink work], 'sv')

      assert_equal %w[dricka arbeta], translated
      query = URI.decode_www_form(URI(captured_request.path).query)
      assert_equal 'dict-chrome-ex', query.to_h['client']
      assert_equal %w[drink work], query.select { |key, _| key == 'q' }.map(&:last)
    end
  end

  def test_batch_parser_prefers_matching_verb_dictionary_alternative
    document = {
      'sentences' => [
        { 'trans' => 'dryck', 'orig' => 'drink' },
        { 'trans' => 'arbete', 'orig' => 'work' }
      ],
      'dict' => [
        { 'pos' => 'noun', 'base_form' => 'drink', 'terms' => ['dryck'] },
        { 'pos' => 'verb', 'base_form' => 'drink', 'terms' => ['dricka'] },
        { 'pos' => 'noun', 'base_form' => 'work', 'terms' => ['arbete'] },
        { 'pos' => 'verb', 'base_form' => 'work', 'terms' => ['arbeta'] }
      ]
    }

    assert_equal %w[dricka arbeta], @lookup.send(:parse_batch_translations, document, %w[drink work])
  end

  def test_pretranslate_batches_translations_in_one_request
    calls = []
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: AcceptLemma.new,
      cache_path: File.join(@directory, 'one-request-cache.json')
    )
    lookup.define_singleton_method(:translate_batch) do |source, texts, target|
      calls << [source, texts, target]
      texts.map { |text| "verb-#{text}" }
    end
    validator = AcceptLemma.new
    lookup.instance_variable_set(:@validator, validator)

    results = lookup.lookup_many([
      { language: 'en', lemma: 'one', target_language: 'nl' },
      { language: 'en', lemma: 'two', target_language: 'nl' },
      { language: 'en', lemma: 'three', target_language: 'nl' }
    ])

    assert_equal 1, calls.length
    assert_equal ['en', %w[one two three], 'nl'], calls.first
    assert_equal %w[verb-one verb-two verb-three], results.map { |result| result[:meaning] }
  end

  def test_google_hebrew_language_code_is_iw
    assert_equal 'iw', GoogleTranslateVerbMeaningLookup::GOOGLE_LANGUAGE_CODES.fetch('he')
  end
  def test_saves_canonical_lemma_when_dictionary_resolves_inflected_translation
    validator = Object.new
    validator.define_singleton_method(:resolve_verb_lemmas) do |language:, candidates:|
      { 'went' => { lemma: 'go', source_ids: ['wiktionary-verb-lemmas'] } }
    end
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'resolved.json')
    )
    lookup.define_singleton_method(:translate) { |_source, _text, _target| 'went' }

    result = lookup.lookup(language: 'en', lemma: 'went', target_language: 'en')

    assert_equal 'go', result[:meaning]
    assert_equal %w[google-translate-web-endpoint wiktionary-verb-lemmas], result[:source_ids]
    assert_equal 'went', lookup.last_translation
  end


  def test_marks_unconfirmed_translation_retryable_after_partial_dictionary_outage
    validator = Object.new
    partial = LexicalValidationPartialResult.new(
      { 'bölmek' => { lemma: 'bölmek', source_ids: ['wiktionary-verb-lemmas'] } },
      retryable_error: 'Wikidata temporarily unavailable.'
    )
    validator.define_singleton_method(:resolve_verb_lemmas) { |language:, candidates:| partial }
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: validator,
      cache_path: File.join(@directory, 'partial-validation.json'),
      fallback_provider: fallback_stub
    )
    lookup.define_singleton_method(:translate_batch) do |_source, texts, _target|
      texts.map { |text| text == 'one' ? 'bölmek' : 'maliyet' }
    end

    results = lookup.lookup_many([
      { language: 'tr', lemma: 'one', target_language: 'tr' },
      { language: 'tr', lemma: 'two', target_language: 'tr' }
    ])

    assert_equal 'bölmek', results[0][:meaning]
    assert_equal true, results[1][:retryable]
    assert_match(/Wikidata temporarily unavailable/, results[1][:error])
  end



  def test_falls_back_to_mymemory_and_uses_the_shared_lemma_validator
    fallback = Object.new
    fallback.define_singleton_method(:translate_only) do |language:, lemma:, target_language:|
      { candidate: 'lopen', source_id: 'mymemory-translation-api' }
    end
    lookup = GoogleTranslateVerbMeaningLookup.new(
      validator: AcceptLemma.new,
      cache_path: File.join(@directory, 'fallback.json'),
      fallback_provider: fallback
    )
    lookup.define_singleton_method(:translate) do |_source, _text, _target|
      @provider_blocked = true
      @provider_block_reason = 'Google HTTP 429'
      raise LexicalValidationTemporaryError, 'Google HTTP 429'
    end

    result = lookup.lookup(language: 'en', lemma: 'run', target_language: 'nl')

    assert_equal 'lopen', result[:meaning]
    assert_equal %w[mymemory-translation-api wikidata-verb-lemmas], result[:source_ids]
  end

  def test_google_rate_limit_is_reported_as_retryable_for_all_affected_words
    response = Net::HTTPTooManyRequests.new('1.1', '429', 'Too Many Requests')
    response.define_singleton_method(:body) { 'rate limited' }
    fake_http = Object.new
    fake_http.define_singleton_method(:request) { |_request| response }

    Net::HTTP.stub(:start, lambda { |_host, _port, **_options, &block| block.call(fake_http) }) do
      lookup = GoogleTranslateVerbMeaningLookup.new(
        validator: AcceptLemma.new,
        cache_path: File.join(@directory, 'rate-limit.json'),
      fallback_provider: fallback_stub
      )
      results = lookup.lookup_many([
        { language: 'en', lemma: 'go', target_language: 'sv' },
        { language: 'en', lemma: 'come', target_language: 'sv' }
      ], concurrency: 1)

      assert results.all? { |result| result[:retryable] }
      assert results.all? { |result| result[:error].match?(/HTTP 429|MyMemory quota exhausted/) }
      assert lookup.provider_blocked?
    end
  end

end
