# frozen_string_literal: true

require 'csv'
require 'fileutils'
require 'json'
require 'net/http'
require 'uri'

# Small, rate-limited PanLex API experiment. This retrieves lexical candidates
# only; target-language verb validation is deliberately a separate stage.
class PanlexVerbCoverageCheck
  ENDPOINT = URI('https://api.panlex.org/ex')
  REQUEST_INTERVAL = 0.55
  MAX_RETRIES = 3
  RETRY_BACKOFF_SECONDS = [2, 5, 10].freeze
  RETRYABLE_HTTP_CODES = %w[429 500 502 503 504].freeze
  DEFAULT_PAIRS = %w[ru:he ru:fa ru:sv].freeze
  PANLEX_LANGUAGE_UIDS = {
    'ru' => 'rus-000',
    'he' => 'heb-000',
    'fa' => 'fas-000',
    'sv' => 'swe-000'
  }.freeze

  def initialize(output_path:, pairs: DEFAULT_PAIRS, input_path: 'data/verb_tables/initial/ru.json', limit: 10)
    @output_path = output_path
    @pairs = pairs
    @input_path = input_path
    @limit = limit.to_i
    raise ArgumentError, 'limit must be positive' unless @limit.positive?
    @last_request_at = nil
  end

  def run
    all_verbs = JSON.parse(File.read(@input_path, encoding: 'UTF-8')).fetch('verbs')
    verbs = evenly_spaced_sample(all_verbs, @limit)
    puts "Sampling #{verbs.length} of #{all_verbs.length} source verbs per language pair"
    rows = []
    @pairs.each do |pair|
      source_language, target_language = pair.split(':', 2)
      source_uid = PANLEX_LANGUAGE_UIDS[source_language]
      target_uid = PANLEX_LANGUAGE_UIDS[target_language]
      unless source_uid && target_uid
        warn "Unsupported PanLex language UID mapping for #{pair}"
        next
      end

      verbs.each do |verb|
        lemma = verb.fetch('infinitive')
        rows << lookup(source_language, target_language, source_uid, target_uid, lemma)
      end
    end

    CSV.open(@output_path, 'w', write_headers: true,
             headers: %w[source_language target_language source_lemma candidates status error]) do |csv|
      rows.each do |row|
        csv << [
          row[:source_language], row[:target_language], row[:source_lemma],
          JSON.generate(row[:candidates]), row[:status], row[:error]
        ]
      end
    end
    print_summary(rows)
    rows
  end

  private

  def evenly_spaced_sample(verbs, limit)
    return verbs if limit >= verbs.length
    return [verbs.first] if limit == 1

    indexes = (0...limit).map do |index|
      (index * (verbs.length - 1).to_f / (limit - 1)).round
    end
    indexes.map { |index| verbs[index] }
  end

  def lookup(source_language, target_language, source_uid, target_uid, lemma)
    body = {
      'uid' => target_uid,
      'truid' => source_uid,
      'trtt' => lemma,
      'trdistance' => 1,
      'include' => 'trq',
      'sort' => 'trq desc',
      'limit' => 20
    }
    response = request_with_retries(body)
    unless response.is_a?(Net::HTTPSuccess)
      payload = JSON.parse(response.body) rescue {}
      return row(source_language, target_language, lemma, [], "http_#{response.code}", payload['message'])
    end

    payload = JSON.parse(response.body)
    records = payload['result'].is_a?(Array) ? payload['result'] : []
    candidates = records.filter_map do |record|
      text = record['tt'].to_s.strip
      text unless text.empty?
    end.uniq
    row(source_language, target_language, lemma, candidates,
        candidates.empty? ? 'no_candidate' : 'candidate_found', nil)
  rescue JSON::ParserError => e
    row(source_language, target_language, lemma, [], 'invalid_response', e.message)
  rescue Timeout::Error, SocketError, SystemCallError => e
    row(source_language, target_language, lemma, [], 'temporary_error', "#{e.class}: #{e.message}")
  end

  def request_with_retries(body)
    attempts = 0
    loop do
      begin
        pace_request
        request = Net::HTTP::Post.new(ENDPOINT)
        request['Accept'] = 'application/json'
        request['Content-Type'] = 'application/json'
        request['User-Agent'] = 'SlovoKlad/1.0 (multilingual verb dictionary research)'
        request.body = JSON.generate(body)
        response = Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true,
                                   open_timeout: 10, read_timeout: 15) do |http|
          http.request(request)
        end
      rescue Timeout::Error, SocketError, SystemCallError
        raise if attempts >= MAX_RETRIES

        sleep(RETRY_BACKOFF_SECONDS[attempts])
        attempts += 1
        next
      end

      if RETRYABLE_HTTP_CODES.include?(response.code) && attempts < MAX_RETRIES
        retry_after = response['Retry-After'].to_s
        delay = retry_after.match?(/\A\d+\z/) ? [retry_after.to_i, 120].min :
          RETRY_BACKOFF_SECONDS[attempts]
        attempts += 1
        sleep(delay)
        next
      end
      return response
    end
  end

  def row(source_language, target_language, lemma, candidates, status, error)
    {
      source_language: source_language,
      target_language: target_language,
      source_lemma: lemma,
      candidates: candidates,
      status: status,
      error: error
    }
  end

  def pace_request
    if @last_request_at
      wait = REQUEST_INTERVAL - (Process.clock_gettime(Process::CLOCK_MONOTONIC) - @last_request_at)
      sleep(wait) if wait.positive?
    end
    @last_request_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def print_summary(rows)
    puts "PanLex direct lexical lookup: #{rows.length} requests"
    rows.group_by { |row| [row[:source_language], row[:target_language]] }.each do |pair, pair_rows|
      found = pair_rows.count { |row| row[:status] == 'candidate_found' }
      errors = pair_rows.count { |row| row[:status] == 'temporary_error' || row[:status].start_with?('http_') }
      puts "#{pair.join(' → ')}: #{found}/#{pair_rows.length} with candidates; #{errors} errors"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ENV.fetch('PANLEX_OUTPUT', 'tmp/verb-meaning-coverage/panlex.csv')
  pairs_value = ENV['PANLEX_PAIRS'].to_s.strip
  pairs_value = PanlexVerbCoverageCheck::DEFAULT_PAIRS.join(',') if pairs_value.empty?
  pairs = pairs_value.split(',').map(&:strip).reject(&:empty?)
  FileUtils.mkdir_p(File.dirname(output))
  limit_value = ENV['PANLEX_LIMIT'].to_s.strip
  limit = Integer(limit_value.empty? ? '10' : limit_value)
  PanlexVerbCoverageCheck.new(output_path: output, pairs: pairs, limit: limit).run
end
