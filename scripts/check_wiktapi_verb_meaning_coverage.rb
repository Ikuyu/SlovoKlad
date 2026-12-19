# frozen_string_literal: true

require 'csv'
require 'fileutils'
require 'json'
require 'net/http'
require 'optparse'
require 'time'
require 'uri'
require_relative '../models/google_translate_verb_meaning_lookup'

# Read-only comparison of WiktAPI dictionary translations with the existing
# Google cache. This script never calls a translation provider.
module WiktApiVerbCoverage
  API_BASE = 'https://api.wiktapi.dev'
  API_EDITION = 'nl'
  SOURCE_LANGUAGE = 'ru'
  TARGET_LANGUAGE = 'nl'
  SPINNER = %w[⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏].freeze
  HEADERS = %w[
    source_lemma source_pos wiktapi_candidates google_candidate
    google_alternatives overlap status source_url error
  ].freeze

  def self.run(argv)
    options = {
      data_file: File.expand_path('../data/verb_tables/initial/ru.json', __dir__),
      cache_file: File.join(Dir.home, '.cache', 'slovoklad', 'verb-meaning-coverage', 'translations.json'),
      output: File.expand_path('../tmp/verb-meaning-coverage/wiktapi.csv', __dir__),
      delay: 0.5
    }
    OptionParser.new do |parser|
      parser.banner = 'Usage: ruby scripts/check_wiktapi_verb_meaning_coverage.rb [options]'
      parser.on('--data-file FILE', 'Russian initial verb dataset') { |value| options[:data_file] = value }
      parser.on('--cache-file FILE', 'Existing Google translation cache (read only)') { |value| options[:cache_file] = value }
      parser.on('--output FILE', 'CSV output path') { |value| options[:output] = value }
      parser.on('--delay SECONDS', Float, 'Delay between API requests (default: 0.5)') { |value| options[:delay] = value }
      parser.on('-h', '--help', 'Show this help') do
        puts parser
        return
      end
    end.parse!(argv)

    raise ArgumentError, 'Request delay cannot be negative.' if options[:delay].negative?

    document = JSON.parse(File.read(options[:data_file], encoding: 'UTF-8'))
    raise ArgumentError, 'Expected Russian verb dataset.' unless document['language'] == SOURCE_LANGUAGE && document['verbs'].is_a?(Array)

    lemmas = document['verbs'].filter_map do |entry|
      lemma = entry.is_a?(Hash) ? entry['infinitive'].to_s.strip : ''
      lemma unless lemma.empty?
    end

    cache = GoogleTranslateVerbMeaningLookup.new(
      cache_path: options[:cache_file],
      validator: Object.new
    )

    puts '# WiktAPI Russian → Dutch verb lookup'
    puts
    puts "- Russian source entries: #{lemmas.length}"
    puts "- API edition: #{API_EDITION} (Dutch Wiktionary edition)"
    puts "- Target language: #{TARGET_LANGUAGE}"
    puts "- Google cache: read only; no Google or MyMemory requests"
    puts

    rows = []
    lemmas.each_with_index do |lemma, index|
      api_result = fetch_candidates(lemma)
      cached = cache.cached_translation_details(
        language: SOURCE_LANGUAGE,
        lemma: lemma,
        target_language: TARGET_LANGUAGE
      )
      google_candidates = cached ? Array(cached[:candidates]).map(&:to_s).map(&:strip).reject(&:empty?).uniq : []
      candidates = api_result[:candidates]
      rows << {
        source_lemma: lemma,
        source_pos: api_result[:source_pos].join(';'),
        wiktapi_candidates: candidates.join(';'),
        google_candidate: cached ? cached[:candidate].to_s : '',
        google_alternatives: google_candidates.join(';'),
        overlap: (candidates & google_candidates).join(';'),
        status: api_result[:status],
        source_url: api_result[:source_url],
        error: api_result[:error]
      }

      percent = ((index + 1) * 100) / lemmas.length
      spinner = SPINNER[(index + 1) % SPINNER.length]
      STDOUT.write("\r#{spinner} WiktAPI: #{index + 1}/#{lemmas.length} (#{percent}%)")
      STDOUT.flush
      sleep options[:delay] if options[:delay].positive? && index < lemmas.length - 1
    end
    STDOUT.write("\n")

    FileUtils.mkdir_p(File.dirname(options[:output]))
    CSV.open(options[:output], 'w', write_headers: true, headers: HEADERS, encoding: 'UTF-8') do |csv|
      rows.each { |row| csv << HEADERS.map { |header| row[header.to_sym] } }
    end

    print_summary(rows, options[:output])
  end

  def self.fetch_candidates(lemma)
    encoded = URI.encode_www_form_component(lemma).tr('+', '%20')
    url = "#{API_BASE}/v1/#{API_EDITION}/word/#{encoded}/translations?lang=#{SOURCE_LANGUAGE}"
    uri = URI(url)
    retries = 0

    loop do
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 8, read_timeout: 15) do |http|
        request = Net::HTTP::Get.new(uri)
        request['Accept'] = 'application/json'
        request['User-Agent'] = 'SlovoKlad-verb-coverage/1.0'
        http.request(request)
      end

      case response
      when Net::HTTPSuccess
        payload = JSON.parse(response.body)
        entries = Array(payload['translations'])
        verb_entries = entries.select { |entry| entry['pos'].to_s.downcase == 'verb' }
        candidates = verb_entries.flat_map do |entry|
          Array(entry['translations']).filter_map do |translation|
            next unless translation.is_a?(Hash)

            language = [
              translation['code'], translation['lang_code'],
              translation['language_code'], translation['lang']
            ].compact.map { |value| value.to_s.downcase }
            next unless language.any? { |value| %w[nl nld dutch nederlands].include?(value) }

            word = translation['word'] || translation['term']
            word.to_s.strip unless word.to_s.strip.empty?
          end
        end.uniq

        status = if verb_entries.empty?
                   entries.empty? ? 'no_entry' : 'source_not_marked_verb'
                 elsif candidates.empty?
                   'no_dutch_verb_translation'
                 else
                   'retrieved'
                 end
        return {
          candidates: candidates,
          source_pos: entries.map { |entry| entry['pos'].to_s }.reject(&:empty?).uniq,
          status: status,
          source_url: url,
          error: ''
        }
      when Net::HTTPNotFound
        return { candidates: [], source_pos: [], status: 'not_found', source_url: url, error: '' }
      when Net::HTTPTooManyRequests, Net::HTTPServerError
        retries += 1
        return { candidates: [], source_pos: [], status: 'temporary', source_url: url, error: "HTTP #{response.code}" } if retries > 3

        retry_after = response['Retry-After'].to_s
        delay = retry_after.match?(/\A\d+\z/) ? [retry_after.to_i, 60].min : [2, 5, 10][retries - 1]
        sleep delay
      else
        return {
          candidates: [], source_pos: [], status: 'http_error',
          source_url: url, error: "HTTP #{response.code}"
        }
      end
    rescue JSON::ParserError, IOError, SystemCallError, Timeout::Error => e
      retries += 1
      return { candidates: [], source_pos: [], status: 'temporary', source_url: url, error: e.message } if retries > 3

      sleep [2, 5, 10][retries - 1]
    end
  end

  def self.print_summary(rows, output)
    counts = rows.group_by { |row| row[:status] }.transform_values(&:length)
    retrieved = counts.fetch('retrieved', 0)
    google_found = rows.count { |row| !row[:google_candidate].empty? }
    overlap = rows.count { |row| !row[:overlap].empty? }

    puts
    puts '## Results'
    puts
    puts '| Metric | Count |'
    puts '|---|---:|'
    puts "| Russian verbs checked | #{rows.length} |"
    puts "| WiktAPI returned Dutch candidates for a Russian verb | #{retrieved} |"
    puts "| No Dutch candidate / no entry | #{rows.length - retrieved - counts.fetch('temporary', 0)} |"
    puts "| Temporary API failures | #{counts.fetch('temporary', 0)} |"
    puts "| Existing Google cache has a candidate | #{google_found} |"
    puts "| Same candidate appears in both sources | #{overlap} |"
    puts
    puts '### API result categories'
    puts
    puts '| Status | Entries |'
    puts '|---|---:|'
    counts.sort.each { |status, count| puts "| #{status} | #{count} |" }
    puts
    puts "- CSV: #{output}"
    puts '- A retrieved item is a translation candidate, not yet proof that the Dutch candidate is a verb.'
    puts '- Google results are read from the persistent cache only; this run makes no translation-provider requests.'
    puts '- WiktAPI data is derived from Wiktionary via kaikki.org; it is not an independent lexical source.'
  end
end

WiktApiVerbCoverage.run(ARGV) if $PROGRAM_NAME == __FILE__
