require 'minitest/autorun'
require 'tempfile'
require_relative '../models/csv_codec'

# The CSV integration test does not exercise ZIP/APKG dependencies.
$LOADED_FEATURES << 'zip.rb'
$LOADED_FEATURES << 'sqlite3.rb'
require_relative '../models/library'

class CsvCodecTest < Minitest::Test
  CardRow = Struct.new(:term, :context, :meaning)

  def with_csv
    Tempfile.create(['slovoklad-csv-', '.csv']) do |file|
      yield file.path
    end
  end

  def test_export_marks_format_and_neutralizes_spreadsheet_formulas
    with_csv do |path|
      cards = [
        CardRow.new('=1+1', nil, 'ordinary'),
        CardRow.new('  @SUM(A1:A2)', 'safe', '+cmd'),
        CardRow.new('literal', nil, "'=already text")
      ]

      assert_equal 3, CsvCodec.export(path, cards, true)
      rows = CSV.read(path, encoding: 'bom|utf-8')
      assert_equal [CsvCodec::MARKER], rows[0]
      assert_equal CsvCodec::HEADERS, rows[1]
      assert_equal "'=1+1", rows[2][0]
      assert_equal "'  @SUM(A1:A2)", rows[3][0]
      assert_equal "'+cmd", rows[3][2]
      assert_equal "''=already text", rows[4][2]
    end
  end

  def test_export_and_import_round_trip_commas_quotes_newlines_and_formulas
    with_csv do |path|
      cards = [
        CardRow.new("term, with comma", "line one\nline two", 'a "quoted" meaning'),
        CardRow.new('=2+2', nil, '-danger'),
        CardRow.new("'=literal formula-looking text", nil, "ordinary")
      ]

      CsvCodec.export(path, cards, true)
      imported = []
      CsvCodec.each_row(path) { |row, _marked| imported << row }
      imported.shift # header

      assert_equal cards.map { |card| [card.term, card.context.to_s, card.meaning] },
                   imported.map { |row| row.map(&:to_s) }
    end
  end

  def test_tsv_import_and_extra_anki_columns_remain_supported
    with_csv do |path|
      File.write(path, "term\tmeaning\ttags\nhello\tworld\tnoun\n")
      rows = []
      CsvCodec.each_row(path) { |row, _marked| rows << row }
      assert_equal ['hello', 'world', 'noun'], rows[1]
    end
  end

  def test_csv_with_a_tab_inside_a_quoted_field_keeps_comma_delimiter
    with_csv do |path|
      File.write(path, %Q{"term\twith tab",meaning\n"hello\tthere",world\n})
      rows = CsvCodec.each_row(path).to_a
      assert_equal ["hello\tthere", 'world'], rows[1][0]
    end
  end

  def test_anki_tab_directive_and_columns_map_front_back_and_ignore_tags
    with_csv do |path|
      File.write(path, "#separator:tab\n#html:true\n#columns:Front\tBack\tTags\nhello\tworld\tnoun\n")
      deck = Deck.new('Anki')
      assert_equal 1, deck.import_csv(path)
      assert_equal [['hello', nil, 'world']], deck.cards.map { |card| [card.term, card.context, card.meaning] }
    end
  end

  def test_anki_comma_directive_and_columns_map_front_back
    with_csv do |path|
      File.write(path, "#separator:comma\n#columns:Front,Back,Tags\nhello,world,noun\n")
      deck = Deck.new('Anki')
      assert_equal 1, deck.import_csv(path)
      assert_equal ['hello', 'world'], [deck.cards.first.term, deck.cards.first.meaning]
    end
  end

  def test_anki_cloze_columns_map_text_and_extra
    with_csv do |path|
      File.write(path, "#separator:tab\n#columns:Text\tExtra\tTags\ncloze prompt\texplanation\tnoun\n")
      deck = Deck.new('Anki')
      assert_equal 1, deck.import_csv(path)
      assert_equal ['cloze prompt', 'explanation'], [deck.cards.first.term, deck.cards.first.meaning]
    end
  end

  def test_tsv_delimiter_detection_handles_quoted_fields_larger_than_sample_window
    with_csv do |path|
      long_field = 'a,b' * 25_000
      File.write(path, %Q{"#{long_field}"\tmeaning\nhello\tworld\n})

      rows = CsvCodec.each_row(path).to_a
      assert_equal ['hello', 'world'], rows.last[0]
    end
  end

  def test_legacy_csv_without_marker_is_not_unquoted
    with_csv do |path|
      File.write(path, %Q{"'=1+1",safe\n})
      rows = []
      CsvCodec.each_row(path) { |row, marked| rows << [row, marked] }
      assert_equal [["'=1+1", 'safe'], false], rows.first
    end
  end

  def test_library_export_and_deck_import_restore_original_card_text
    with_csv do |path|
      original_cards = [
        Card.new('=1+1', "context, with comma", "meaning with\nnewline"),
        Card.new('ordinary', nil, '+formula'),
        Card.new("'=literal formula-looking text", nil, "ordinary")
      ]
      library = Library.new
      deck = Deck.new('Imported')

      assert_equal 3, library.export_csv(path, original_cards, true)
      assert_equal 3, deck.import_csv(path)
      assert_equal original_cards.map { |card| [card.term, card.context, card.meaning] },
                   deck.cards.map { |card| [card.term, card.context, card.meaning] }
    end
  end

  def test_empty_and_metadata_rows_are_parsed_as_records
    with_csv do |path|
      File.write(path, "#{CsvCodec::MARKER}\nterm,context,meaning\n")
      rows = []
      CsvCodec.each_row(path) { |row, marked| rows << [row, marked] }
      assert_equal [[['term', 'context', 'meaning'], true]], rows
    end
  end
end
