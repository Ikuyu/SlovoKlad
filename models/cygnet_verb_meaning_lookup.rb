# frozen_string_literal: true

require 'fileutils'
require 'net/http'
require 'sqlite3'
require 'tmpdir'
require 'uri'
require 'zlib'

# Looks up direct verb-to-verb equivalents in the Cygnet multilingual
# WordNet database. The database is downloaded only after explicit consent.
class CygnetVerbMeaningLookup
  DATABASE_URL = 'https://github.com/omwn/cygnet/releases/download/2026.12.05/cygnet.db.gz'
  SOURCE_ID = 'cygnet-multilingual-wordnet'
  SOURCE = {
    'id' => SOURCE_ID,
    'name' => 'Cygnet multilingual WordNet',
    'url' => 'https://github.com/omwn/cygnet',
  }.freeze
  DEFAULT_DATABASE_PATH = File.join(Dir.home, '.cache', 'slovoklad', 'cygnet.db')
  LANGUAGE_CODES = { 'ar' => 'arb' }.freeze

  class << self
    attr_writer :database_path

    def database_path
      @database_path || DEFAULT_DATABASE_PATH
    end

    def available?
      File.file?(database_path) && File.size?(database_path)
    end

    # Streams the compressed release to disk, then expands it atomically.
    def download!
      destination = database_path
      FileUtils.mkdir_p(File.dirname(destination))
      compressed = "#{destination}.gz.part"
      expanded = "#{destination}.part"
      uri = URI(DATABASE_URL)
      request = Net::HTTP::Get.new(uri)
      request['User-Agent'] = 'SlovoKlad'
      request['Accept'] = 'application/octet-stream'

      redirects = 0
      loop do
        redirect_to = nil
        Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: 15, read_timeout: 120) do |http|
          http.request(request) do |response|
            if response.is_a?(Net::HTTPRedirection)
              redirect_to = response['location']
            elsif response.is_a?(Net::HTTPSuccess)
              File.open(compressed, 'wb') do |file|
                response.read_body { |chunk| file.write(chunk) }
              end
            else
              raise "Cygnet download failed: HTTP #{response.code}"
            end
          end
        end
        break unless redirect_to

        redirects += 1
        raise 'Cygnet download redirected too many times.' if redirects > 5

        uri = URI.join(uri.to_s, redirect_to)
        request = Net::HTTP::Get.new(uri)
        request['User-Agent'] = 'SlovoKlad'
        request['Accept'] = 'application/octet-stream'
      end

      Zlib::GzipReader.open(compressed) do |gzip|
        File.open(expanded, 'wb') do |file|
          IO.copy_stream(gzip, file)
        end
      end

      # Validate the SQLite file before making it visible to the application.
      database = SQLite3::Database.new(expanded)
      database.get_first_value('SELECT COUNT(*) FROM languages')
      # The release database does not guarantee indexes for both exact and
      # normalized forms; add them once so large verb tables remain responsive.
      database.execute(
        'CREATE INDEX IF NOT EXISTS idx_slovoklad_cygnet_form_entry ON forms(form, entry_rowid, rank)'
      )
      database.execute(
        'CREATE INDEX IF NOT EXISTS idx_slovoklad_cygnet_normalized_entry ON forms(normalized_form, entry_rowid, rank)'
      )
      database.close
      File.rename(expanded, destination)
      destination
    ensure
      FileUtils.rm_f(compressed) if defined?(compressed)
      FileUtils.rm_f(expanded) if defined?(expanded)
    end
  end

  def initialize(database_path: self.class.database_path)
    raise Errno::ENOENT, "Cygnet database not found: #{database_path}" unless File.file?(database_path)

    @database = SQLite3::Database.new(database_path, readonly: true)
    @database.results_as_hash = true
  end

  def lookup_many(requests)
    Array(requests).map { |request| lookup(**request.slice(:language, :lemma, :target_language)) }
  end

  def lookup(language:, lemma:, target_language:)
    source_language = LANGUAGE_CODES.fetch(language.to_s.downcase, language.to_s.downcase)
    target = LANGUAGE_CODES.fetch(target_language.to_s.downcase, target_language.to_s.downcase)
    source = lemma.to_s.strip
    return { error: 'Empty source form.' } if source.empty?

    normalized = normalize_form(source)
    rows = @database.execute(
      <<~SQL, [source_language, source, normalized, target]
        SELECT DISTINCT target_form.form AS target_lemma
        FROM forms AS source_form
        JOIN entries AS source_entry ON source_entry.rowid = source_form.entry_rowid
        JOIN languages AS source_language ON source_language.rowid = source_entry.language_rowid
        JOIN senses AS source_sense ON source_sense.entry_rowid = source_entry.rowid
        JOIN synsets ON synsets.rowid = source_sense.synset_rowid
        JOIN senses AS target_sense ON target_sense.synset_rowid = synsets.rowid
        JOIN entries AS target_entry ON target_entry.rowid = target_sense.entry_rowid
        JOIN languages AS target_language ON target_language.rowid = target_entry.language_rowid
        JOIN forms AS target_form ON target_form.entry_rowid = target_entry.rowid
        WHERE source_language.code = ?
          AND (source_form.form = ? OR source_form.normalized_form = ?)
          AND source_entry.pos = 'VERB'
          AND synsets.pos = 'VERB'
          AND target_language.code = ?
          AND target_entry.pos = 'VERB'
          AND target_form.rank = 0
        ORDER BY target_form.form
      SQL
    )
    meanings = rows.map { |row| row['target_lemma'].to_s.strip }.reject(&:empty?).uniq
    return { error: 'No target-language verb was found in a shared verb synset.' } if meanings.empty?

    { meaning: meanings.join('; '), source_ids: [SOURCE_ID] }
  rescue SQLite3::Exception => error
    { error: "Cygnet lookup failed: #{error.message}", retryable: false }
  end

  def sources_for(source_ids)
    Array(source_ids).include?(SOURCE_ID) ? [SOURCE] : []
  end

  def close
    @database.close if @database && !@database.closed?
  end

  private

  def normalize_form(value)
    value.unicode_normalize(:nfkd).downcase.gsub(/\p{Mn}/, '')
  end
end
