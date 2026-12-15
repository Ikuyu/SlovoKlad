# frozen_string_literal: true

require_relative 'google_translate_deck_language_detector'
require_relative 'cloudflare_ai_context_generator'
require_relative 'language_detection_error'

# Coordinates language detection and AI context generation without coupling
# the workflow to either provider implementation.
class DeckContextGenerationService
  BATCH_SIZE = 10
  LANGUAGE_SAMPLE_SIZE = 5
  MAX_GENERATION_ATTEMPTS = 3

  def initialize(language_detector: GoogleTranslateDeckLanguageDetector.new,
                 context_generator: CloudflareAiContextGenerator.new)
    @language_detector = language_detector
    @context_generator = context_generator
  end

  def generate_library(library, overwrite_existing: false, target_language: nil)
    stats = {
      processed_decks: 0,
      empty_decks_skipped: 0,
      language_undetermined: 0,
      contexts_generated: 0,
      contexts_already_present: 0,
      contexts_overwritten: 0,
      generation_failed: 0,
      generation_stopped: false,
      generation_errors: [],
      generation_rejections: Hash.new(0),
      decks_skipped_after_quota: 0,
      quota_exhausted: false
    }
    retry_detection = []
    retry_generation = []

    each_deck(library) do |deck|
      next if stats[:generation_stopped]

      cards = Array(deck.cards)
      if cards.empty?
        stats[:empty_decks_skipped] += 1
        next
      end

      stats[:contexts_already_present] += cards.count { |card| present?(card.context) } unless overwrite_existing
      if !overwrite_existing && cards.all? { |card| present?(card.context) }
        stats[:processed_decks] += 1
        next
      end
      if stats[:generation_stopped]
        next
      elsif stats[:quota_exhausted]
        stats[:decks_skipped_after_quota] += 1
        next
      end

      if target_language
        stats[:processed_decks] += 1
        generate_for_deck(deck, target_language, stats, retry_generation, overwrite_existing: overwrite_existing)
      else
        language, transient_failure = detect_deck_language(cards)
        if language
          stats[:processed_decks] += 1
          generate_for_deck(deck, language, stats, retry_generation, overwrite_existing: overwrite_existing)
        elsif transient_failure
          retry_detection << deck
        else
          stats[:language_undetermined] += 1
        end
      end
    end

    # Retry temporary detection failures after the first pass, not immediately.
    retry_detection.each do |deck|
      break if stats[:generation_stopped]

      if stats[:quota_exhausted]
        stats[:decks_skipped_after_quota] += 1
        next
      end

      language, = detect_deck_language(Array(deck.cards))
      if language
        stats[:processed_decks] += 1
        generate_for_deck(deck, language, stats, retry_generation, overwrite_existing: overwrite_existing)
      else
        stats[:language_undetermined] += 1
      end
    end

    # Retry incomplete batches after all decks have been visited. Invalid
    # model output is often stochastic, so retry only the unresolved cards
    # instead of making the user rerun the entire CLI command.
    pending_retries = retry_generation
    (MAX_GENERATION_ATTEMPTS - 1).times do |retry_index|
      break if pending_retries.empty? || stats[:quota_exhausted] || stats[:generation_stopped]

      next_retries = retry_index == MAX_GENERATION_ATTEMPTS - 2 ? nil : []
      pending_retries.each do |item|
        break if stats[:quota_exhausted] || stats[:generation_stopped]

        generate_batch(item[:deck], item[:entries], item[:language], stats, next_retries, overwrite_existing: overwrite_existing)
      end
      pending_retries = next_retries || []
    end

    stats
  end

  private

  def each_deck(library)
    Array(library.subjects).each do |subject|
      Array(subject.sources).each do |source|
        Array(source.decks).each { |deck| yield deck }
      end
    end
  end

  def detect_deck_language(cards)
    transient_failure = false
    Array(cards).each_slice(LANGUAGE_SAMPLE_SIZE) do |batch|
      terms = batch.map { |card| card.term.to_s }.reject { |term| term.strip.empty? }
      next if terms.length < GoogleTranslateDeckLanguageDetector::MIN_TERMS

      begin
        language = @language_detector.detect_language(terms: terms)
        return [language, transient_failure] if language
      rescue LanguageDetectionError => e
        return [nil, transient_failure] unless e.retryable

        transient_failure = true
      end
    end
    [nil, transient_failure]
  end

  def generate_for_deck(deck, language, stats, retry_generation, overwrite_existing: false)
    targets = overwrite_existing ? Array(deck.cards) : Array(deck.cards).reject { |card| present?(card.context) }
    targets.each_slice(BATCH_SIZE) do |batch|
      break if stats[:quota_exhausted] || stats[:generation_stopped]

      generate_batch(deck, batch, language, stats, retry_generation, overwrite_existing: overwrite_existing)
    end
  end

  def generate_batch(deck, cards, language, stats, retry_generation, overwrite_existing: false)
    entries = Array(cards).each_with_index.map do |card, index|
      { id: index.to_s, term: card.term.to_s, meaning: card.meaning.to_s }
    end

    begin
      generated = @context_generator.generate_many(language: language, entries: entries)
    rescue ContextGenerationError => e
      if stats[:generation_errors].length < 3 && !stats[:generation_errors].include?(e.message)
        stats[:generation_errors] << e.message.to_s[0, 400]
      end
      if e.quota_exhausted
        stats[:quota_exhausted] = true
      elsif e.retryable && retry_generation
        retry_generation << { deck: deck, entries: cards, language: language }
      else
        stats[:generation_failed] += cards.length
        stats[:generation_stopped] = true unless e.retryable
      end
      return
    end

    unresolved = []
    rejection_reasons = Hash.new(0)
    Array(cards).each_with_index do |card, index|
      context = generated[index.to_s].to_s.strip
      if (overwrite_existing || !present?(card.context)) && valid_context?(context)
        stats[:contexts_overwritten] += 1 if present?(card.context)
        card.context = context
        stats[:contexts_generated] += 1
      else
        if overwrite_existing || !present?(card.context)
          unresolved << card
          rejection_reasons[context_rejection_reason(context)] += 1
        end
      end
    end

    if unresolved.any?
      if retry_generation
        retry_generation << { deck: deck, entries: unresolved, language: language }
      else
        stats[:generation_failed] += unresolved.length
        rejection_reasons.each { |reason, count| stats[:generation_rejections][reason] += count }
        if stats[:generation_errors].length < 3
          reasons = rejection_reasons.sort.map { |reason, count| "#{count} #{reason}" }
          stats[:generation_errors] << "AI contexts rejected: #{reasons.join(', ')}."
        end
      end
    end
  end

  def valid_context?(context)
    words = context.to_s.scan(/[\p{L}\p{M}\p{N}]+(?:['’][\p{L}\p{M}]+)*/)
    !context.to_s.match?(/[\r\n]/) && words.length.between?(3, 10)
  end

  def context_rejection_reason(context)
    return 'missing responses' if context.empty?
    return 'multi-line responses' if context.match?(/[\r\n]/)

    word_count = context.scan(/[\p{L}\p{M}\p{N}]+(?:['’][\p{L}\p{M}]+)*/).length
    return "too short (#{word_count} words)" if word_count < 3
    return "too long (#{word_count} words)" if word_count > 10

    'otherwise invalid responses'
  end

  def present?(value)
    !value.to_s.strip.empty?
  end
end
