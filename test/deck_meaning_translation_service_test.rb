# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../models/deck_meaning_translation_service'

class DeckMeaningTranslationServiceTest < Minitest::Test
  Card = Struct.new(:term, :meaning)
  Deck = Struct.new(:cards)
  Source = Struct.new(:decks)
  Subject = Struct.new(:sources)
  Library = Struct.new(:subjects)

  class StubService < DeckMeaningTranslationService
    attr_reader :samples, :targets

    def initialize
      super
      @samples = []
      @targets = []
    end

    private

    def detect_target_language(examples)
      @samples.concat(examples)
      'fr'
    end

    def translate(term, target)
      @targets << [term, target]
      "translated #{term}"
    end
  end

  def build_library(cards)
    Library.new([Subject.new([Source.new([Deck.new(cards)])])])
  end

  def test_detects_target_language_from_five_existing_meanings_and_fills_only_blanks
    cards = [
      Card.new('bonjour', 'un'),
      Card.new('merci', 'deux'),
      Card.new('maison', 'trois'),
      Card.new('livre', 'quatre'),
      Card.new('soleil', 'hola'),
      Card.new('eau', 'six'),
      Card.new('arbre', ''),
      Card.new('fleur', '   ')
    ]
    service = StubService.new

    stats = service.fill_library(build_library(cards))

    assert_equal %w[un deux trois quatre hola], service.samples
    assert_equal [['arbre', 'fr'], ['fleur', 'fr']], service.targets
    assert_equal 'six', cards[5].meaning
    assert_equal 'translated arbre', cards[6].meaning
    assert_equal 'translated fleur', cards[7].meaning
    assert_equal 2, stats[:translated]
    assert_equal 'fr', stats[:target_language]
  end

  def test_fills_only_target_decks_but_samples_meanings_from_the_whole_library
    target_deck = Deck.new([Card.new('term to learn', '')])
    reference_deck = Deck.new([
      Card.new('sample one', 'meaning one'),
      Card.new('sample two', 'meaning two'),
      Card.new('sample three', 'meaning three'),
      Card.new('untouched term', '')
    ])
    library = Library.new([Subject.new([Source.new([target_deck, reference_deck])])])
    service = StubService.new

    stats = service.fill_library(library, target_decks: [target_deck])

    assert_equal %w[meaning-one meaning-two meaning-three], service.samples.map { |value| value.tr(' ', '-') }
    assert_equal 'translated term to learn', target_deck.cards.first.meaning
    assert_equal '', reference_deck.cards.last.meaning
    assert_equal 1, stats[:translated]
  end

  def test_requires_at_least_three_existing_meanings_for_language_detection
    cards = [Card.new('hello', 'hallo'), Card.new('world', 'wereld'), Card.new('term', '')]

    error = assert_raises(DeckMeaningTranslationService::TranslationError) do
      StubService.new.fill_library(build_library(cards))
    end

    assert_match(/At least 3 existing meanings/, error.message)
  end

  def test_stops_before_translation_when_no_existing_meanings_can_be_sampled
    cards = [Card.new('hello', ''), Card.new('world', nil)]

    error = assert_raises(DeckMeaningTranslationService::TranslationError) do
      StubService.new.fill_library(build_library(cards))
    end

    assert_match(/No existing meanings/, error.message)
    assert_equal ['', nil], cards.map(&:meaning)
  end

  def test_returns_without_language_detection_when_every_meaning_is_filled
    cards = [Card.new('hello', 'hallo')]
    service = StubService.new

    stats = service.fill_library(build_library(cards))

    assert_empty service.samples
    assert_equal 0, stats[:translated]
    assert_equal 1, stats[:skipped]
  end

  def test_continues_after_an_individual_translation_error
    cards = [Card.new('known', 'bonjour'), Card.new('known2', 'merci'), Card.new('known3', 'maison'), Card.new('first', ''), Card.new('second', '')]
    service = StubService.new
    service.define_singleton_method(:translate) do |term, target|
      raise DeckMeaningTranslationService::TranslationError, 'temporary network error' if term == 'first'

      "translated #{term} to #{target}"
    end

    stats = service.fill_library(build_library(cards))

    assert_equal '', cards[3].meaning
    assert_equal 'translated second to fr', cards[4].meaning
    assert_equal 1, stats[:failed]
    assert_equal 1, stats[:translated]
  end
end
