# frozen_string_literal: true

require 'csv'
require 'fileutils'
require 'json'
require 'zlib'
require_relative '../models/google_translate_verb_meaning_lookup'
require_relative 'check_verb_meaning_coverage'

module EnglishBridgeSemiticSample
  ROOT = File.expand_path('..', __dir__)
  LANGUAGES = {
    'fa' => %w[بودن داشتن کردن رفتن آمدن دیدن خوردن گفتن گرفتن دادن],
    'ar' => %w[كَانَ أَكَلَ شَرِبَ ذَهَبَ جَاءَ قَالَ كَتَبَ قَرَأَ عَمِلَ فَهِمَ],
    'he' => %w[להיות לדבר לדעת לראות לעשות ללכת לבוא לאכול לשתות לכתוב]
  }.freeze
  HEADERS = %w[source_language source_lemma english_gloss dutch_candidates confirmed_dutch_verbs status error].freeze

  class DeferredValidator
    def resolve_verb_lemmas(language:, candidates:)
      LexicalValidationPartialResult.new(
        {},
        retryable_error: 'Dutch verb validation is deferred until the English-to-Dutch retrieval step.'
      )
    end
  end

  def self.load_glosses(directory)
    wanted = LANGUAGES.to_h { |language, words| [language, words.to_h { |word| [word, []] }] }
    LANGUAGES.each_key do |language|
      path = File.join(directory, "#{language}-extract.jsonl.gz")
      Zlib::GzipReader.open(path) do |gzip|
        gzip.each_line do |line|
          record = JSON.parse(line)
          lemma = record['word'].to_s.unicode_normalize(:nfc)
          next unless wanted.dig(language, lemma)
          next unless record['pos'] == 'verb'

          Array(record['senses']).each do |sense|
            Array(sense['glosses']).each do |gloss|
              text = gloss.to_s.strip
              wanted[language][lemma] << text unless text.empty?
            end
          end
        rescue JSON::ParserError
          next
        end
      end
    end
    wanted
  end

  def self.run
    cache_dir = File.join(Dir.home, '.cache', 'slovoklad', 'verb-meaning-coverage')
    FileUtils.mkdir_p(cache_dir)
    cache_path = File.join(cache_dir, 'translations.json')
    lookup = nil
    lookup = GoogleTranslateVerbMeaningLookup.new(
      cache_path: cache_path,
      validator: DeferredValidator.new,
      fallback_provider: VerbMeaningCoverage::DisabledFallback.new { lookup && lookup.provider_blocked? }
    )

    results = load_glosses(ENV.fetch('WIKTIONARY_DUMP_DIR', 'tmp/wiktionary-english-dumps'))
    requests = []
    gloss_owner = {}
    results.each do |language, words|
      words.each do |lemma, glosses|
        glosses.uniq.first(3).each do |gloss|
          key = [gloss.downcase, 'nl']
          gloss_owner[key] ||= []
          gloss_owner[key] << [language, lemma, gloss]
          requests << { language: 'en', lemma: gloss, target_language: 'nl' }
        end
      end
    end
    requests.uniq! { |request| [request[:lemma].downcase, request[:target_language]] }
    translations = lookup.lookup_many(requests, on_progress: lambda do |done, total|
      STDOUT.write("\rEnglish bridge → Dutch: #{done}/#{total}")
      STDOUT.flush
      STDOUT.write("\n") if done == total
    end)

    candidate_by_gloss = {}
    requests.each_with_index do |request, index|
      result = translations[index] || {}
      candidate_by_gloss[[request[:lemma].downcase, 'nl']] = {
        candidates: Array(result[:candidates] || result[:candidate]).map(&:to_s).reject(&:empty?),
        meaning: result[:meaning].to_s,
        error: result[:error].to_s,
        retryable: result[:retryable] == true
      }
    end

    all_candidates = candidate_by_gloss.values.flat_map { |item| item[:candidates] }.uniq
    validator = WiktionaryVerbLemmaValidator.new
    validation = {}
    validation_error = nil
    begin
      validation = validator.verb_candidates?(language: 'nl', candidates: all_candidates)
    rescue LexicalValidationTemporaryError => error
      validation_error = error.message
    end

    rows = []
    results.each do |language, words|
      words.each do |lemma, glosses|
        glosses.uniq.first(3).each do |gloss|
          details = candidate_by_gloss[[gloss.downcase, 'nl']] || { candidates: [], meaning: '', error: '', retryable: false }
          confirmed = details[:candidates].select { |candidate| validation[candidate] == true }
          status = if confirmed.any?
                     'dutch_verb_confirmed'
                   elsif validation_error || details[:retryable]
                     'temporary'
                   elsif details[:candidates].empty?
                     'no_dutch_candidate'
                   else
                     'no_dutch_verb_confirmed'
                   end
          rows << [language, lemma, gloss, details[:candidates].join(';'), confirmed.join(';'), status,
                   [details[:error], validation_error].reject(&:empty?).join(' | ')]
        end
      end
    end

    output = ENV.fetch('BRIDGE_SAMPLE_OUTPUT', 'tmp/english-bridge-semitic-sample.csv')
    FileUtils.mkdir_p(File.dirname(output))
    CSV.open(output, 'w', write_headers: true, headers: HEADERS) { |csv| rows.each { |row| csv << row } }

    puts '# English bridge sample: Farsi / Arabic / Hebrew → English → Dutch'
    puts
    puts "| Language | Source verbs | English glosses | Dutch verb confirmed | No candidate | No verb confirmed | Temporary |"
    puts '|---|---:|---:|---:|---:|---:|---:|'
    LANGUAGES.each do |language, words|
      subset = rows.select { |row| row[0] == language }
      puts "| #{language} | #{words.length} | #{subset.length} | #{subset.count { |row| row[5] == 'dutch_verb_confirmed' }} | #{subset.count { |row| row[5] == 'no_dutch_candidate' }} | #{subset.count { |row| row[5] == 'no_dutch_verb_confirmed' }} | #{subset.count { |row| row[5] == 'temporary' }} |"
    end
    puts
    puts "- Total English glosses checked: #{rows.length}"
    puts "- CSV: #{output}"
    puts "- Reused translation cache: #{cache_path}"
    puts '- Only English glosses are translated; the original Farsi, Arabic and Hebrew words are not sent to Google.'
    puts '- MyMemory fallback is disabled for this controlled experiment.'
  end
end

EnglishBridgeSemiticSample.run if $PROGRAM_NAME == __FILE__
