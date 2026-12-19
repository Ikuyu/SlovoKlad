# frozen_string_literal: true

require_relative 'google_translate_deck_language_detector'
require_relative 'google_translate_verb_meaning_lookup'
require_relative 'sourced_verb_meaning_lookup'
require_relative 'verb_meaning_lookup_factory'

# Fills missing meanings in one verb table without replacing existing entries.
class VerbTableMeaningFillService
  def initialize(language_detector: GoogleTranslateDeckLanguageDetector.new, lookup: nil, strategy: 'google')
    @language_detector = language_detector
    @lookup = lookup || VerbMeaningLookupFactory.build(strategy: strategy)
  end

  def fill(table, target_language: nil)
    meaning_language = table.meaning_language.to_s.strip.downcase
    meanings = Array(table.verbs).filter_map do |verb|
      value = if meaning_language.empty?
                verb.meaning.to_s.strip.empty? ? verb.meanings.values.first : verb.meaning
              else
                verb.meaning_for(meaning_language)
              end
      text = value.to_s.strip
      text unless text.empty?
    end.uniq

    language = target_language.to_s.strip.downcase
    if language.empty?
      return { language_undetermined: true, filled: 0, skipped: 0 } if meanings.length < GoogleTranslateDeckLanguageDetector::MIN_TERMS

      language = @language_detector.detect_language(terms: meanings.first(GoogleTranslateDeckLanguageDetector::MIN_TERMS)).to_s.strip.downcase
    end
    return { language_undetermined: true, filled: 0, skipped: 0 } unless language.match?(/\A[a-z]{2,3}\z/)

    tasks = []
    skipped = 0
    Array(table.verbs).each do |verb|
      if !verb.meaning_for(language).to_s.strip.empty?
        skipped += 1
        next
      end
      tasks << { verb: verb, request: { language: table.language, lemma: verb.infinitive, target_language: language } }
    end

    return { language: language, filled: 0, skipped: skipped, failed: 0, nothing_to_do: true } if tasks.empty?

    results = @lookup.lookup_many(tasks.map { |task| task[:request] })
    filled = 0
    tasks.each_with_index do |task, index|
      result = results[index] || {}
      next if result[:meaning].to_s.strip.empty?

      verb = task[:verb]
      verb.set_meaning(language, result[:meaning])
      verb.source_ids = (Array(verb.source_ids) + Array(result[:source_ids])).uniq
      @lookup.sources_for(result[:source_ids]).each do |source|
        table.sources << source unless Array(table.sources).any? { |item| item['id'] == source['id'] }
      end
      filled += 1
    end
    table.meaning_language = language
    @lookup.close if @lookup.respond_to?(:close)
    { language: language, filled: filled, skipped: skipped, failed: tasks.length - filled }
  end
end
