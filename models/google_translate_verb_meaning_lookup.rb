# frozen_string_literal: true

require 'cgi'
require 'digest'
require 'fileutils'
require 'json'
require 'net/http'
require 'thread'
require 'uri'
require_relative 'mymemory_verb_meaning_lookup'
require_relative 'composite_verb_lemma_validator'

# Supports Google's public consumer endpoint and official Cloud Translation Basic API v2.
# Custom endpoints must implement the consumer batch endpoint protocol.
class GoogleVerbCandidates < String
  attr_reader :alternatives

  def initialize(primary, alternatives)
    super(primary)
    @alternatives = Array(alternatives).dup.freeze
  end
end

class GoogleTranslateVerbMeaningLookup
  GOOGLE_SOURCE_ID = 'google-translate-web-endpoint'
  GOOGLE_CLOUD_SOURCE_ID = 'google-cloud-translation-api'
  WIKIDATA_SOURCE_ID = 'wikidata-verb-lemmas'
  WIKTIONARY_SOURCE_ID = 'wiktionary-verb-lemmas'
  MYMEMORY_SOURCE_ID = 'mymemory-translation-api'
  ENDPOINT = 'https://translate.google.com/translate_a/single'
  BATCH_ENDPOINT = 'https://translate.googleapis.com/translate_a/t'
  BATCH_SIZE = 50
  MAX_BATCH_CHARACTERS = 3500
  GOOGLE_LANGUAGE_CODES = { 'he' => 'iw' }.freeze
  # The public consumer endpoint is rate-limited; a single paced worker is
  # more reliable than parallel bursts for large verb tables.
  DEFAULT_CONCURRENCY = 1
  MIN_REQUEST_INTERVAL = 0.35

  def initialize(endpoint: ENDPOINT, batch_endpoint: BATCH_ENDPOINT, provider: :endpoint,
                 api_key: nil, batch_endpoint_for_single: false,
                 validator: CompositeVerbLemmaValidator.new,
                 cache_path: File.join(Dir.home, '.cache', 'slovoklad', 'verb_meanings.json'),
                 fallback_provider: nil)
    @endpoint = endpoint
    @batch_endpoint = batch_endpoint
    @batch_endpoint_for_single = batch_endpoint_for_single
    @provider = provider.to_s
    @api_key = api_key.to_s
    @validator = validator
    @cache_path = cache_path
    @fallback_provider = fallback_provider || MyMemoryVerbMeaningLookup.new(
      validator: validator,
      cache_path: "#{cache_path}.mymemory"
    )
    @cache = load_cache
    @cache_mutex = Mutex.new
    @provider_blocked = false
    @provider_block_reason = nil
    @provider_mutex = Mutex.new
    @request_mutex = Mutex.new
    @last_request_at = nil
    @last_error = nil
    @last_translation = nil
  end

  attr_reader :last_error, :last_translation

  def provider_blocked?
    @provider_mutex.synchronize { @provider_blocked }
  end

  def provider_block_reason
    @provider_mutex.synchronize { @provider_block_reason }
  end

  # Batch API: translate independent source forms concurrently, then validate
  # all candidates for each target language in one batched lexical-validation pass.
  # Each result contains :meaning/:source_ids on success, or :error/:candidate.
  def lookup_many(requests, concurrency: DEFAULT_CONCURRENCY, on_progress: nil)
    items = Array(requests)
    results = Array.new(items.length)
    pretranslate_batches(items)
    queue = Queue.new
    progress_mutex = Mutex.new
    completed = 0
    items.each_index { |index| queue << index }
    workers = [[concurrency.to_i, 1].max, 8].min.times.map do
      Thread.new do
        loop do
          index = queue.pop(true)
          request = items[index]
          begin
            source_language = request.fetch(:language).to_s.strip.downcase
            target = request.fetch(:target_language).to_s.strip.downcase
            source_text = (request[:text] || request[:lemma]).to_s
            unless source_language.match?(/\A[a-z]{2,3}\z/) && target.match?(/\A[a-z]{2,3}\z/)
              raise ArgumentError, 'Source and target language codes must be 2 or 3 letters.'
            end
            if source_text.strip.empty?
              results[index] = { error: 'Empty source form.' }
              next
            end
            translated = cached_translation(source_language, source_text, target)
            translation = if translated
                            {
                              candidate: translated,
                              candidates: cached_translation_candidates(source_language, source_text, target) || translation_candidates(translated),
                              source_id: translation_source_id
                            }
                          else
                            translate_with_fallback(source_language, source_text, target)
                          end
            if translation[:candidate].to_s.strip.empty?
              results[index] = {
                error: translation[:error] || 'All available translation providers returned no translation.',
                retryable: translation[:retryable] == true
              }
            else
              results[index] = {
                candidate: translation[:candidate],
                candidates: Array(translation[:candidates] || translation_candidates(translation[:candidate])),
                target: target,
                translation_source_id: translation[:source_id] || translation_source_id
              }
            end
          rescue StandardError => e
            transient_network_error = e.is_a?(LexicalValidationTemporaryError) ||
                                      e.is_a?(Timeout::Error) || e.is_a?(SocketError) ||
                                      e.is_a?(SystemCallError)
            results[index] = { error: e.message, retryable: transient_network_error }
          ensure
            progress_mutex.synchronize do
              completed += 1
              on_progress.call(completed, items.length) if on_progress
            end
          end
        end
      rescue ThreadError
        # Queue is empty.
      end
    end
    workers.each(&:join)

    items.each_index.group_by { |index| results[index] && results[index][:target] }.each do |target, indexes|
      next if target.nil?

      begin
        candidates = indexes.flat_map { |index| Array(results[index][:candidates] || results[index][:candidate]) }.uniq
        validation = validate_candidates(target, candidates)
        retryable_validation_error = validation.retryable_error if validation.respond_to?(:retryable_error)

        # A syntactically valid translation is not necessarily a verb. When
        # Google's candidate cannot be confirmed and lexical validation is
        # available, try MyMemory; both providers use the same target validator.
        fallback_results = {}
        # A fallback translation cannot be confirmed while the lexical sources
        # are temporarily unavailable. Defer those requests instead of consuming
        # the fallback provider's quota for candidates we cannot validate yet.
        unless retryable_validation_error
          indexes.each do |index|
            original = results[index]
            candidate = original[:candidate]
            confirmed = Array(original[:candidates] || candidate).any? do |option|
              cached_confirmation(target, option, validation)
            end
            next if confirmed || original[:translation_source_id] == MYMEMORY_SOURCE_ID

            request = items[index]
            fallback = @fallback_provider.translate_only(
              language: request.fetch(:language),
              lemma: request[:text] || request[:lemma],
              target_language: target
            )
            fallback_results[index] = fallback
          rescue StandardError => e
            fallback_results[index] = { error: e.message, retryable: temporary_error?(e) }
          end
        end

        fallback_candidates = fallback_results.values.filter_map { |result| result[:candidate] }.uniq
        fallback_validation = fallback_candidates.empty? ? {} : validate_candidates(target, fallback_candidates)
        fallback_retryable_error = fallback_validation.retryable_error if fallback_validation.respond_to?(:retryable_error)

        indexes.each do |index|
          original = results[index]
          original_candidate = original[:candidate]
          original_options = Array(original[:candidates] || original_candidate)
          selected_candidate = original_options.find do |option|
            cached_confirmation(target, option, validation)
          end
          confirmed = selected_candidate && cached_confirmation(target, selected_candidate, validation)
          selected_candidate ||= original_candidate
          selected_source = original[:translation_source_id] || GOOGLE_SOURCE_ID

          unless confirmed
            fallback = fallback_results[index]
            if fallback && fallback[:candidate]
              fallback_candidate = fallback[:candidate]
              fallback_confirmation = cached_confirmation(target, fallback_candidate, fallback_validation)
              if fallback_confirmation
                confirmed = fallback_confirmation
                selected_candidate = fallback_candidate
                selected_source = fallback[:source_id] || MYMEMORY_SOURCE_ID
              end
            end
          end

          results[index] = if confirmed
                             canonical, validation_sources = confirmation_details(selected_candidate, confirmed)
                             {
                               meaning: canonical,
                               candidate: selected_candidate,
                               source_ids: ([selected_source] + Array(validation_sources)).uniq
                             }
                           elsif (fallback_results[index] && fallback_results[index][:retryable]) ||
                                 retryable_validation_error || fallback_retryable_error
                             retryable_errors = []
                             fallback_result = fallback_results[index]
                             retryable_errors << fallback_result[:error] if fallback_result && fallback_result[:retryable]
                             retryable_errors.concat([
                               retryable_validation_error,
                               fallback_retryable_error,
                               'The translation candidate is not confirmed as a usual verb lemma in the target language.'
                             ].compact)
                             retryable_errors.uniq!
                             {
                               error: retryable_errors.join(' '),
                               candidate: fallback_results.dig(index, :candidate) || original_candidate,
                               retryable: true
                             }
                           else
                             fallback_error = fallback_results.dig(index, :error)
                             {
                               error: fallback_error || 'The translation candidate is not confirmed as a usual verb lemma in the target language; no alternative provider candidate was confirmed.',
                               candidate: fallback_results.dig(index, :candidate) || original_candidate
                             }
                           end
        end
      rescue LexicalValidationTemporaryError => e
        indexes.each { |index| results[index] = { error: e.message, candidate: results[index][:candidate], retryable: true } }
      rescue StandardError => e
        indexes.each { |index| results[index] = { error: e.message, candidate: results[index][:candidate] } }
      end
    end
    save_cache
    results
  end

  # Translate ordinary vocabulary without applying verb-lemma validation.
  # Results use the same provider/cache/fallback pipeline as verb meanings.
  def translate_texts(requests)
    items = Array(requests)
    @generic_text_translation = true
    begin
      pretranslate_batches(items) if items.length > 1

      results = items.map do |request|
        source_language = request.fetch(:language).to_s.strip.downcase
        target = request.fetch(:target_language).to_s.strip.downcase
        source_text = request.fetch(:text).to_s
        begin
          unless source_language.match?(/\A[a-z]{2,3}\z/) && target.match?(/\A[a-z]{2,3}\z/)
            raise ArgumentError, 'Source and target language codes must be 2 or 3 letters.'
          end
          raise ArgumentError, 'Empty source text.' if source_text.strip.empty?

          cached = cached_translation(source_language, source_text, target)
          translation = if cached
                          { candidate: cached, source_id: translation_source_id }
                        else
                          translate_with_fallback(source_language, source_text, target)
                        end
          if translation[:candidate].to_s.strip.empty?
            { error: translation[:error] || 'No translation was returned.', retryable: translation[:retryable] == true }
          else
            { meaning: translation[:candidate].to_s.strip, source_ids: [translation[:source_id] || translation_source_id] }
          end
        rescue StandardError => e
          retryable = e.is_a?(LexicalValidationTemporaryError) || e.is_a?(Timeout::Error) ||
                      e.is_a?(SocketError) || e.is_a?(SystemCallError)
          { error: e.message, retryable: retryable }
        end
      end
      save_cache
      results
    ensure
      @generic_text_translation = false
    end
  end

  def lookup(language:, lemma:, target_language:)
    result = lookup_many([{ language: language, lemma: lemma, target_language: target_language }]).first || {}
    @last_error = result[:error]
    @last_translation = result[:candidate]
    result[:meaning] ? result.slice(:meaning, :source_ids) : nil
  end

  def sources_for(source_ids)
    sources = {
      GOOGLE_SOURCE_ID => {
        'id' => GOOGLE_SOURCE_ID,
        'name' => 'Google Translate web endpoint (unofficial)',
        'provider' => 'Google',
        'url' => 'https://translate.google.com/'
      },
      GOOGLE_CLOUD_SOURCE_ID => {
        'id' => GOOGLE_CLOUD_SOURCE_ID,
        'name' => 'Google Cloud Translation API v2',
        'provider' => 'Google Cloud',
        'url' => 'https://cloud.google.com/translate/docs/basic/translating-text'
      },
      WIKIDATA_SOURCE_ID => {
        'id' => WIKIDATA_SOURCE_ID,
        'name' => 'Wikidata Lexemes',
        'provider' => 'Wikidata',
        'url' => 'https://www.wikidata.org/wiki/Wikidata:Lexicographical_data/Documentation'
      },
      MYMEMORY_SOURCE_ID => {
        'id' => MYMEMORY_SOURCE_ID,
        'name' => 'MyMemory Translation API',
        'provider' => 'Translated',
        'url' => 'https://mymemory.translated.net/doc/spec.php'
      },
      WIKTIONARY_SOURCE_ID => {
        'id' => WIKTIONARY_SOURCE_ID,
        'name' => 'Wiktionary verb entries and form-of templates',
        'provider' => 'Wiktionary',
        'url' => 'https://en.wiktionary.org/'
      },
      'dbnary-verb-lemmas' => {
        'id' => 'dbnary-verb-lemmas',
        'name' => 'DBnary structured lexical entries',
        'provider' => 'DBnary',
        'url' => 'https://kaiko.getalp.org/about-dbnary/dataset/'
      },
      'dbnary-derived-lexeme' => {
        'id' => 'dbnary-derived-lexeme',
        'name' => 'DBnary explicit derivational relations',
        'provider' => 'DBnary',
        'url' => 'https://kaiko.getalp.org/about-dbnary/dataset/'
      }
    }
    Array(source_ids).filter_map { |source_id| sources[source_id] }
  end

  # Read a previously retrieved translation and its dictionary alternatives
  # without invoking any translation provider or fallback.
  def cached_translation_details(language:, lemma:, target_language:)
    source_language = language.to_s.strip.downcase
    target = target_language.to_s.strip.downcase
    source_text = lemma.to_s
    return nil if source_text.strip.empty?

    translated = cached_translation(source_language, source_text, target)
    return nil if translated.to_s.strip.empty?

    alternatives = cached_translation_candidates(source_language, source_text, target)
    {
      candidate: translated.to_s,
      candidates: alternatives || translation_candidates(translated)
    }
  end

  private

  def validate_candidates(target, candidates)
    validation = {}
    uncached = candidates.reject { |candidate| cache_value(cache_key('target-verb-lemma', target, candidate)) }
    if uncached.any?
      if @validator.respond_to?(:resolve_verb_lemmas)
        validation = @validator.resolve_verb_lemmas(language: target, candidates: uncached)
      elsif @validator.respond_to?(:usual_verb_lemmas?)
        validation = @validator.usual_verb_lemmas?(language: target, candidates: uncached)
      else
        uncached.each do |candidate|
          validation[candidate] = @validator.usual_verb_lemma?(language: target, candidate: candidate)
        end
      end
      uncached.each do |candidate|
        cache_set(cache_key('target-verb-lemma', target, candidate), validation[candidate]) if validation[candidate]
      end
    end
    validation
  end

  def cached_confirmation(target, candidate, validation)
    cache_value(cache_key('target-verb-lemma', target, candidate)) || validation[candidate]
  end

  def confirmation_details(candidate, confirmed)
    if confirmed.is_a?(Hash)
      canonical = confirmed[:lemma] || confirmed['lemma'] || confirmed[:meaning] || confirmed['meaning']
      sources = confirmed[:source_ids] || confirmed['source_ids'] || [WIKTIONARY_SOURCE_ID]
    else
      canonical = candidate
      sources = confirmed == true ? [WIKIDATA_SOURCE_ID] : Array(confirmed)
    end
    [canonical, sources]
  end

  def temporary_error?(error)
    error.is_a?(LexicalValidationTemporaryError) || error.is_a?(Timeout::Error) ||
      error.is_a?(SocketError) || error.is_a?(SystemCallError)
  end

  # Translate uncached forms in real HTTP batches. Requests are grouped by
  # source/target language and split by both item count and encoded payload size.
  # A provider outage stops further Google batches for this run; workers then use
  # the existing fallback path instead of generating one request per remaining word.
  def pretranslate_batches(items)
    return if items.length < 2

    grouped = Hash.new { |hash, key| hash[key] = [] }
    items.each_with_index do |request, index|
      source_language = request.fetch(:language).to_s.strip.downcase
      target = request.fetch(:target_language).to_s.strip.downcase
      source_text = (request[:text] || request[:lemma]).to_s
      next unless source_language.match?(/\A[a-z]{2,3}\z/) &&
                  target.match?(/\A[a-z]{2,3}\z/) && !source_text.strip.empty?
      next unless cached_translation(source_language, source_text, target).nil?

      grouped[[source_language, target]] << [index, source_text]
    end

    grouped.each do |(source_language, target), entries|
      unique_texts = entries.map(&:last).uniq
      batch = []
      batch_characters = 0
      flush = lambda do
        next if batch.empty? || provider_blocked?

        begin
          translations = translate_batch(source_language, batch, target)
          batch.zip(translations).each do |source_text, translated|
            cache_set(cache_key('translation', @provider, @batch_endpoint, source_language, source_text, target), translated)
          end
          # Persist each completed provider batch immediately. If a later batch
          # is interrupted, earlier translations and dictionary alternatives
          # remain available for the next run.
          save_cache
        rescue LexicalValidationTemporaryError, Timeout::Error, SocketError, SystemCallError
          # translate_batch marks Google unavailable; remaining items use fallback.
        end
        batch = []
        batch_characters = 0
      end

      unique_texts.each do |source_text|
        encoded_size = URI.encode_www_form_component(source_text).bytesize
        if !batch.empty? && (batch.length >= BATCH_SIZE ||
                             batch_characters + encoded_size > MAX_BATCH_CHARACTERS)
          flush.call
        end
        break if provider_blocked?

        batch << source_text
        batch_characters += encoded_size
      end
      flush.call
      break if provider_blocked?
    end
  end

  # Google’s undocumented dictionary translation endpoint accepts repeated q
  # parameters. Unlike /single, this returns a response for multiple texts.
  def translate_batch(source_language, source_texts, target_language)
    return [] if source_texts.empty?

    if @provider == 'cloud_api'
      raise ArgumentError, 'A Google Cloud Translation API key is required.' if @api_key.strip.empty?

      uri = URI('https://translation.googleapis.com/language/translate/v2')
      uri.query = URI.encode_www_form('key' => @api_key)
      request = Net::HTTP::Post.new(uri)
      request['Content-Type'] = 'application/json'
      request['Accept'] = 'application/json'
      request.body = JSON.generate(
        q: source_texts,
        source: source_language,
        target: target_language,
        format: 'text'
      )
    else
      uri = URI(@batch_endpoint)
      params = [
        ['client', 'dict-chrome-ex'],
        ['sl', GOOGLE_LANGUAGE_CODES.fetch(source_language, source_language)],
        ['tl', GOOGLE_LANGUAGE_CODES.fetch(target_language, target_language)]
      ]
      source_texts.each { |source_text| params << ['q', source_text] }
      uri.query = URI.encode_www_form(params)
      request = Net::HTTP::Get.new(uri)
      request['Accept'] = 'application/json'
      request['User-Agent'] = 'Mozilla/5.0 (compatible; SlovoKlad/1.0)'
    end
    wait_for_request_slot
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 30) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      reason = "Google Translate batch endpoint is temporarily unavailable (HTTP #{response.code}); remaining words will be retried later."
      block_google_provider(reason)
      raise LexicalValidationTemporaryError, reason
    end

    begin
      document = JSON.parse(response.body)
    rescue JSON::ParserError
      reason = 'Google Translate batch endpoint returned a non-JSON response; remaining words will be retried later.'
      block_google_provider(reason)
      raise LexicalValidationTemporaryError, reason
    end

    translations = if @provider == 'cloud_api'
                      entries = document.is_a?(Hash) ? document.dig('data', 'translations') : nil
                      unless entries.is_a?(Array) && entries.length == source_texts.length
                        raise LexicalValidationTemporaryError, 'Google Cloud Translation API returned an unexpected response.'
                      end
                      entries.map { |entry| CGI.unescapeHTML(entry['translatedText'].to_s).strip }
                    else
                      parse_batch_translations(document, source_texts, target_language, source_language)
                    end
    if translations.length != source_texts.length || translations.any? { |text| text.to_s.strip.empty? }
      reason = 'Google Translate batch response did not contain one translation per input; remaining words will be retried later.'
      block_google_provider(reason)
      raise LexicalValidationTemporaryError, reason
    end

    translations
  rescue Timeout::Error, SocketError, SystemCallError => e
    reason = "Google Translate batch endpoint is temporarily unreachable (#{e.class}: #{e.message}); remaining words will be retried later."
    block_google_provider(reason)
    raise LexicalValidationTemporaryError, reason
  end

  def parse_batch_translations(document, source_texts, target_language = nil, source_language = nil)
    if document.is_a?(Hash) && document['sentences'].is_a?(Array)
      sentences = document['sentences']
      translations = source_texts.map do |source_text|
        matching = sentences.select { |sentence| sentence.is_a?(Hash) && sentence['orig'].to_s == source_text }
        matching = sentences if matching.empty? && source_texts.length == sentences.length
        text = matching.filter_map { |sentence| sentence['trans'] if sentence.is_a?(Hash) }.join.strip
        unless @generic_text_translation
          candidates = extract_batch_dictionary_verb(document['dict'], source_text, source_texts.length)
          remember_translation_candidates(source_language, source_text, target_language, candidates) if source_language && candidates
          text = candidates || text
        end
        text
      end
      return translations
    end

    if document.is_a?(Array) && document.length == source_texts.length
      return document.map do |entry|
        case entry
        when String
          entry.strip
        when Hash
          sentence_text = Array(entry['sentences']).filter_map do |sentence|
            sentence['trans'] if sentence.is_a?(Hash)
          end.join.strip
          if sentence_text.empty? && !@generic_text_translation
            candidates = extract_batch_dictionary_verb(entry['dict'], nil, 1)
            remember_translation_candidates(source_language, source_texts.first, target_language, candidates) if source_language && source_texts.length == 1 && candidates
            sentence_text = candidates
          end
          sentence_text
        when Array
          if entry[0].is_a?(String)
            entry[0].strip
          elsif entry[0].is_a?(Array)
            entry[0].filter_map { |segment| segment[0] if segment.is_a?(Array) && segment[0].is_a?(String) }.join.strip
          else
            ''
          end
        else
          ''
        end
      end
    end

    # A few endpoint variants return the standard single-query array structure.
    if source_texts.length == 1 && document.is_a?(Array)
      dictionary_verb = extract_verb_dictionary_translation(document, source_language, source_texts.first, target_language) unless @generic_text_translation
      segments = document[0]
      translated = dictionary_verb || Array(segments).filter_map do |segment|
        segment[0] if segment.is_a?(Array) && segment[0].is_a?(String)
      end.join.strip
      return [translated]
    end

    []
  end

  def extract_batch_dictionary_verb(dictionary, source_text, input_count)
    entries = Array(dictionary).select do |entry|
      entry.is_a?(Hash) && entry['pos'].to_s.casecmp?('verb')
    end
    if source_text
      matching = entries.select { |entry| entry['base_form'].to_s.casecmp?(source_text) }
      return nil if matching.empty?
      entries = matching
    end
    return nil if entries.empty? || (source_text.nil? && input_count > 1 && entries.length > 1)

    candidates = entries.flat_map { |entry| Array(entry['terms']) }.select { |term| term.is_a?(String) }.map(&:strip).reject(&:empty?).uniq
    candidates.empty? ? nil : GoogleVerbCandidates.new(candidates.first, candidates)
  end

  def block_google_provider(reason)
    @provider_mutex.synchronize do
      @provider_blocked = true
      @provider_block_reason ||= reason
    end
  end

  def translate_with_fallback(source_language, source_text, target_language)
    unless provider_blocked?
      begin
        return { candidate: translate(source_language, source_text, target_language), source_id: translation_source_id }
      rescue LexicalValidationTemporaryError, Timeout::Error, SocketError, SystemCallError => google_error
        fallback = @fallback_provider.translate_only(
          language: source_language,
          lemma: source_text,
          target_language: target_language
        )
        return fallback.merge(error: "#{google_error.message} MyMemory fallback: #{fallback[:error]}") unless fallback[:candidate].to_s.empty?

        return {
          error: "#{google_error.message} MyMemory fallback: #{fallback[:error]}",
          retryable: true
        }
      end
    end

    @fallback_provider.translate_only(
      language: source_language,
      lemma: source_text,
      target_language: target_language
    )
  end

  def translation_candidates(value)
    value.respond_to?(:alternatives) ? value.alternatives : [value].compact
  end

  def cached_translation_candidates(source_language, source_text, target_language)
    value = cache_value(cache_key('translation-candidates', @provider, @batch_endpoint,
                                  source_language, source_text, target_language))
    candidates = Array(value).select { |candidate| candidate.is_a?(String) && !candidate.strip.empty? }
    candidates.empty? ? nil : candidates
  end

  def remember_translation_candidates(source_language, source_text, target_language, candidates)
    values = Array(candidates.respond_to?(:alternatives) ? candidates.alternatives : candidates)
             .map { |candidate| candidate.to_s.strip }.reject(&:empty?).uniq
    cache_set(cache_key('translation-candidates', @provider, @batch_endpoint,
                        source_language, source_text, target_language), values) if values.any?
  end

  def cached_translation(source_language, source_text, target_language)
    @cache_mutex.synchronize { @cache[cache_key('translation', @provider, @batch_endpoint, source_language, source_text, target_language)] }
  end

  def cache_value(key)
    @cache_mutex.synchronize { @cache[key] }
  end

  def cache_set(key, value)
    @cache_mutex.synchronize { @cache[key] = value }
  end

  def translate(source_language, source_text, target_language)
    if @provider == 'cloud_api' || @batch_endpoint_for_single || @batch_endpoint != BATCH_ENDPOINT
      translated = translate_batch(source_language, [source_text], target_language).first
      cache_set(cache_key('translation', @provider, @batch_endpoint, source_language, source_text, target_language), translated)
      return translated
    end

    uri = URI(@endpoint)
    uri.query = URI.encode_www_form(
      'client' => 'gtx',
      'sl' => GOOGLE_LANGUAGE_CODES.fetch(source_language, source_language),
      'tl' => GOOGLE_LANGUAGE_CODES.fetch(target_language, target_language),
      'dt' => %w[t bd],
      'q' => source_text
    )
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/json'
    request['User-Agent'] = 'Mozilla/5.0 (compatible; SlovoKlad/1.0)'
    wait_for_request_slot
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 8, read_timeout: 20) { |http| http.request(request) }
    unless response.is_a?(Net::HTTPSuccess)
      if %w[403 429 500 502 503 504].include?(response.code)
        reason = "Google Translate endpoint is temporarily blocked or unavailable (HTTP #{response.code}); remaining words will be retried later."
        @provider_mutex.synchronize do
          @provider_blocked = true
          @provider_block_reason ||= reason
        end
        raise LexicalValidationTemporaryError, reason
      end
      raise "Google Translate HTTP #{response.code}: #{response.body.to_s[0, 200]}"
    end
    begin
      document = JSON.parse(response.body)
    rescue JSON::ParserError
      reason = 'Google Translate returned a non-JSON response; provider disabled for this run and words should be retried later.'
      @provider_mutex.synchronize do
        @provider_blocked = true
        @provider_block_reason ||= reason
      end
      raise LexicalValidationTemporaryError, reason
    end
    # Prefer Google's verb-specific dictionary alternative over a context-free
    # translation that may default to a noun (e.g. drink -> dryck).
    dictionary_verb = extract_verb_dictionary_translation(document, source_language, source_text, target_language) unless @generic_text_translation
    segments = document.is_a?(Array) ? document[0] : nil
    translated = dictionary_verb || Array(segments).filter_map do |segment|
      segment[0] if segment.is_a?(Array) && segment[0].is_a?(String)
    end.join.strip
    if translated.empty?
      reason = 'Google Translate returned no translation segments; provider disabled for this run and words should be retried later.'
      @provider_mutex.synchronize do
        @provider_blocked = true
        @provider_block_reason ||= reason
      end
      raise LexicalValidationTemporaryError, reason
    end
    cache_set(cache_key('translation', @provider, @batch_endpoint, source_language, source_text, target_language), translated)
    translated
  end

  # Dictionary alternatives are grouped by source-word part of speech.
  # Verb-table input is known to be verbal, so prefer the target equivalents
  # in Google's verb group. Ordinary translation remains the fallback.
  def extract_verb_dictionary_translation(document, source_language = nil, source_text = nil, target_language = nil)
    return nil unless document.is_a?(Array)

    verb_entries = Array(document[1]).select do |entry|
      entry.is_a?(Array) && entry[0].to_s.casecmp?('verb')
    end
    terms = verb_entries.flat_map { |entry| Array(entry[1]) }
    candidates = terms.flat_map do |term|
      case term
      when String then [term]
      when Array then term.grep(String)
      else []
      end
    end.map(&:strip).reject(&:empty?)
    return nil if candidates.empty?

    remember_translation_candidates(source_language, source_text, target_language, candidates) if source_language && source_text && target_language
    GoogleVerbCandidates.new(candidates.first, candidates)
  end

  # Pace all worker threads through one shared gate so concurrency cannot
  # create request bursts against Google's unofficial endpoint.
  def wait_for_request_slot
    @request_mutex.synchronize do
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      if @last_request_at
        remaining = MIN_REQUEST_INTERVAL - (now - @last_request_at)
        sleep(remaining) if remaining.positive?
      end
      @last_request_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end

  def translation_source_id
    @provider == 'cloud_api' ? GOOGLE_CLOUD_SOURCE_ID : GOOGLE_SOURCE_ID
  end

  def cache_key(*parts)
    Digest::SHA256.hexdigest(parts.join("\0"))
  end

  def load_cache
    return {} unless File.file?(@cache_path)
    JSON.parse(File.read(@cache_path, encoding: 'UTF-8'))
  rescue JSON::ParserError, SystemCallError
    {}
  end

  def save_cache
    snapshot = @cache_mutex.synchronize { @cache.dup }
    return if snapshot.empty? && !File.exist?(@cache_path)

    FileUtils.mkdir_p(File.dirname(@cache_path))
    temporary_path = "#{@cache_path}.tmp"
    File.write(temporary_path, JSON.pretty_generate(snapshot), encoding: 'UTF-8')
    File.rename(temporary_path, @cache_path)
  rescue SystemCallError
    nil
  end
end
