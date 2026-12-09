require 'csv'

# CSV handling shared by SlovoKlad's exporter and importer.
# The marker lets SlovoKlad reverse formula-neutralizing prefixes on re-import.
module CsvCodec
  MARKER = '# slovoklad-csv-v1'.freeze
  HEADERS = %w[term context meaning].freeze
  FORMULA_PREFIX = /\A[\u0000-\u0020]*[=+\-@]/

  module_function

  def formula_like?(value)
    value.to_s.match?(FORMULA_PREFIX)
  end

  def spreadsheet_safe(value)
    text = value.to_s

    # Prefix formulas for spreadsheet safety. Also escape an existing leading
    # apostrophe when the remainder looks formula-like, so import can distinguish
    # original text from the apostrophe added above.
    return "'#{text}" if formula_like?(text)
    return "'#{text}" if text.start_with?("'") && formula_like?(text[1..])

    text
  end

  def restore_value(value, marked_export)
    text = value.to_s
    return text unless marked_export

    # A doubled apostrophe represents an original apostrophe followed by a
    # formula-like value. Remove only the extra export-escaping apostrophe.
    return text[1..] if text.start_with?("''") && formula_like?(text[2..])

    # A single apostrophe was added to neutralize a formula on export.
    return text[1..] if text.start_with?("'") && formula_like?(text[1..])

    text
  end

  def export(filename, cards, include_header)
    CSV.open(filename, 'w:utf-8') do |csv|
      csv << [MARKER]
      csv << HEADERS if include_header
      cards.each do |card|
        csv << [card.term, card.context, card.meaning].map { |value| spreadsheet_safe(value) }
      end
    end
    cards.length
  end

  def detect_delimiter(filename)
    scores = [",", "\t"].map do |candidate|
      begin
        # Parse complete logical records rather than a fixed-size byte sample.
        # A byte cutoff can land inside a quoted multiline field and make both
        # candidates appear malformed, silently selecting the wrong delimiter.
        rows = CSV.foreach(
          filename,
          col_sep: candidate,
          encoding: 'bom|utf-8',
          liberal_parsing: true
        ).take(20)
        [
          rows.count { |row| row.length > 1 },
          rows.sum(&:length),
          rows.map(&:length).max || 0
        ]
      rescue CSV::MalformedCSVError
        [0, 0, 0]
      end
    end

    (scores[1] <=> scores[0]).positive? ? "\t" : ","
  end

  def each_row(filename)
    return enum_for(__method__, filename) unless block_given?

    directives = {}
    File.open(filename, 'r:bom|utf-8') do |file|
      file.each_line do |line|
        break unless line.start_with?('#')

        key, value = line.chomp.split(':', 2)
        directives[key] = value if value
      end
    end

    delimiter = case directives['#separator']&.downcase
                when 'tab', '\\t'
                  "\t"
                when 'comma'
                  ','
                else
                  detect_delimiter(filename)
                end
    columns = directives['#columns']&.split(delimiter)&.map(&:strip)
    metadata = { columns: columns, separator: delimiter }

    marked_export = false
    CSV.foreach(
      filename,
      col_sep: delimiter,
      encoding: 'bom|utf-8',
      liberal_parsing: true
    ) do |row|
      next if row.nil? || row.empty?

      if !marked_export && row == [MARKER]
        marked_export = true
        next
      end

      yield row.map { |value| restore_value(value, marked_export) }, marked_export, metadata
    end
  end
end
