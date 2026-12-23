# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/deck_context_generation_service'

class DeckContextGenerationServiceTest < Minitest::Test
  Card = Struct.new(:id, :term, :meaning, :context)
  Deck = Struct.new(:cards, :language_code)
  Source = Struct.new(:decks)
  Subject = Struct.new(:sources)
  Library = Struct.new(:subjects)

  class Detector
    attr_reader :samples

    def initialize(results)
      @results = results
      @samples = []
    end

    def detect_language(terms:)
      @samples << terms
      @results.shift
    end
  end

  class Generator
    attr_reader :calls

    def initialize
      @calls = []
    end

    def generate_many(language:, entries:)
      @calls << [language, entries]
      entries.to_h do |entry|
        [entry[:id], 'The learner uses this word.']
      end
    end
  end

  def test_detects_language_from_terms_and_fills_only_empty_contexts
    existing = Card.new('1', 'bonjour', 'hello', 'Existing context stays untouched.')
    empty = Card.new('2', 'merci', 'thank you', nil)
    extra = [
      Card.new('3', 'maison', 'house', nil),
      Card.new('4', 'livre', 'book', nil),
      Card.new('5', 'chat', 'cat', nil)
    ]
    deck = Deck.new([existing, empty] + extra, 'en')
    detector = Detector.new(['fr'])
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(Library.new([Subject.new([Source.new([deck])])]))

    assert_equal 'Existing context stays untouched.', existing.context
    assert_equal 'The learner uses this word.', empty.context
    assert_equal [%w[bonjour merci maison livre chat]], detector.samples
    assert_equal 'fr', generator.calls.first.first
    assert_equal 4, stats[:contexts_generated]
    assert_equal 1, stats[:contexts_already_present]
    assert_equal 1, stats[:processed_decks]
  end

  def test_tries_the_next_five_terms_when_detection_is_unclear
    cards = %w[a b c d e f g h i j].map.with_index do |term, index|
      Card.new(index.to_s, term, 'meaning', nil)
    end
    deck = Deck.new(cards, 'de')
    detector = Detector.new([nil, 'nl'])
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(Library.new([Subject.new([Source.new([deck])])]))

    assert_equal 2, detector.samples.length
    assert_equal %w[a b c d e], detector.samples[0]
    assert_equal %w[f g h i j], detector.samples[1]
    assert_equal 'nl', generator.calls.first.first
    assert_equal 10, stats[:contexts_generated]
  end

  def test_skips_empty_decks_and_reports_undetermined_language
    empty_deck = Deck.new([], 'en')
    unclear_deck = Deck.new([Card.new('1', 'x', '', nil), Card.new('2', 'y', '', nil)], 'nl')
    detector = Detector.new([])
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(
      Library.new([Subject.new([Source.new([empty_deck, unclear_deck])])])
    )

    assert_equal 1, stats[:empty_decks_skipped]
    assert_equal 1, stats[:language_undetermined]
    assert_empty generator.calls
  end



  def test_daily_quota_stops_generation_for_later_decks
    make_cards = lambda do |prefix|
      %w[one two three four five].map.with_index do |term, index|
        Card.new("#{prefix}-#{index}", term, 'meaning', nil)
      end
    end
    decks = [Deck.new(make_cards.call('a'), 'en'), Deck.new(make_cards.call('b'), 'en')]
    detector = Detector.new(['en', 'en'])
    calls = 0
    generator = Object.new
    generator.define_singleton_method(:generate_many) do |language:, entries:|
      calls += 1
      raise CloudflareAiContextGenerator::GenerationError.new(
        'Daily neuron quota exhausted.', retryable: true, quota_exhausted: true
      )
    end
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(Library.new([Subject.new([Source.new(decks)])]))

    assert_equal 1, calls
    assert_equal true, stats[:quota_exhausted]
    assert_equal 1, stats[:decks_skipped_after_quota]
  end

  def test_permanent_language_detection_error_skips_only_that_deck
    cards = %w[one two three].map.with_index do |term, index|
      Card.new(index.to_s, term, 'meaning', nil)
    end
    deck = Deck.new(cards, 'en')
    detector = Object.new
    detector.define_singleton_method(:detect_language) do |terms:|
      raise LanguageDetectionError, 'Unsupported response.'
    end
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(Library.new([Subject.new([Source.new([deck])])]))

    assert_equal 1, stats[:language_undetermined]
    assert_empty generator.calls
  end

  def test_retries_temporary_generation_failure_after_initial_pass
    cards = %w[one two three four five].map.with_index do |term, index|
      Card.new(index.to_s, term, 'meaning', nil)
    end
    deck = Deck.new(cards, 'en')
    detector = Detector.new(['en'])
    calls = 0
    generator = Object.new
    generator.define_singleton_method(:generate_many) do |language:, entries:|
      calls += 1
      raise CloudflareAiContextGenerator::GenerationError.new('temporary', retryable: true) if calls == 1

      entries.to_h { |entry| [entry[:id], 'The learner uses it.'] }
    end
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(Library.new([Subject.new([Source.new([deck])])]))

    assert_equal 2, calls
    assert_equal 5, stats[:contexts_generated]
    assert_equal 0, stats[:generation_failed]
  end
  def test_reports_word_count_reason_for_invalid_context
    cards = %w[one two three].map.with_index do |term, index|
      Card.new(index.to_s, term, 'meaning', nil)
    end
    deck = Deck.new(cards, 'en')
    detector = Detector.new(['en'])
    generator = Object.new
    generator.define_singleton_method(:generate_many) do |language:, entries:|
      entries.to_h { |entry| [entry[:id], 'Too short.'] }
    end
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(
      Library.new([Subject.new([Source.new([deck])])]),
      target_language: 'en'
    )

    assert_equal 3, stats[:generation_failed]
    assert_equal 3, stats[:generation_rejections]['too short (2 words)']
  end

  def test_retries_rejected_contexts_twice_before_counting_them_as_failed
    cards = %w[one two three four five].map.with_index do |term, index|
      Card.new(index.to_s, term, 'meaning', nil)
    end
    deck = Deck.new(cards, 'en')
    detector = Detector.new(['en'])
    calls = 0
    generator = Object.new
    generator.define_singleton_method(:generate_many) do |language:, entries:|
      calls += 1
      text = calls < 3 ? 'Too short.' : 'The learner uses this word in context.'
      entries.to_h { |entry| [entry[:id], text] }
    end
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(Library.new([Subject.new([Source.new([deck])])]))

    assert_equal 3, calls
    assert_equal 5, stats[:contexts_generated]
    assert_equal 0, stats[:generation_failed]
  end


  def test_overwrites_existing_contexts_only_when_requested
    cards = [
      Card.new('1', 'bonjour', 'hello', 'Old context one.'),
      Card.new('2', 'merci', 'thanks', 'Old context two.'),
      Card.new('3', 'maison', 'house', nil)
    ]
    deck = Deck.new(cards, 'en')
    detector = Detector.new(['fr'])
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(
      Library.new([Subject.new([Source.new([deck])])]),
      overwrite_existing: true,
      target_language: 'fr'
    )

    assert_equal 3, stats[:contexts_generated]
    assert_equal 2, stats[:contexts_overwritten]
    assert_equal 0, stats[:contexts_already_present]
    assert_equal 'The learner uses this word.', cards[0].context
    assert_equal 'The learner uses this word.', cards[1].context
    assert_equal 'The learner uses this word.', cards[2].context
  end

  def test_keeps_existing_contexts_when_overwrite_is_not_requested
    existing = Card.new('1', 'bonjour', 'hello', 'Existing context stays.')
    missing = Card.new('2', 'merci', 'thanks', nil)
    deck = Deck.new([existing, missing], 'fr')
    detector = Detector.new(['fr'])
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(
      Library.new([Subject.new([Source.new([deck])])]),
      target_language: 'fr'
    )

    assert_equal 'Existing context stays.', existing.context
    assert_equal 'The learner uses this word.', missing.context
    assert_equal 1, stats[:contexts_already_present]
    assert_equal 0, stats[:contexts_overwritten]
  end

  def test_uses_explicit_target_language_without_detecting_from_card_terms
    cards = [
      Card.new('1', 'one', 'meaning', nil),
      Card.new('2', 'two', 'meaning', nil)
    ]
    deck = Deck.new(cards, nil)
    detector = Detector.new([])
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(
      Library.new([Subject.new([Source.new([deck])])]),
      target_language: 'nl'
    )

    assert_empty detector.samples
    assert_equal 'nl', generator.calls.first.first
    assert_equal 2, stats[:contexts_generated]
    assert_equal 1, stats[:processed_decks]
    assert_equal 0, stats[:language_undetermined]
  end

  def test_does_not_attempt_automatic_detection_with_fewer_than_five_terms
    cards = %w[one two three four].map.with_index do |term, index|
      Card.new(index.to_s, term, 'meaning', nil)
    end
    deck = Deck.new(cards, nil)
    detector = Detector.new(['en'])
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)

    stats = service.generate_library(Library.new([Subject.new([Source.new([deck])])]))

    assert_empty detector.samples
    assert_empty generator.calls
    assert_equal 1, stats[:language_undetermined]
  end

  def test_generates_contexts_for_multiple_decks_using_one_explicit_target_language
    first_cards = [Card.new('1', 'hello', 'hallo', nil), Card.new('2', 'world', 'wereld', nil)]
    second_cards = [Card.new('3', 'goodbye', 'tot ziens', nil)]
    first_deck = Deck.new(first_cards, 'en')
    second_deck = Deck.new(second_cards, 'nl')
    detector = Detector.new([])
    generator = Generator.new
    service = DeckContextGenerationService.new(language_detector: detector, context_generator: generator)
    library = Library.new([
      Subject.new([
        Source.new([first_deck]),
        Source.new([second_deck])
      ])
    ])

    stats = service.generate_library(library, target_language: 'nl')

    assert_empty detector.samples
    assert_equal 2, generator.calls.length
    assert generator.calls.all? { |language, _entries| language == 'nl' }
    assert_equal 3, stats[:contexts_generated]
    assert_equal 2, stats[:processed_decks]
    assert_equal 'The learner uses this word.', first_cards.first.context
    assert_equal 'The learner uses this word.', second_cards.first.context
  end

end
