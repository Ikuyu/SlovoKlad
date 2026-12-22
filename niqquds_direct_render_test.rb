# frozen_string_literal: true

# Direct terminal renderer experiment for Hebrew niqqud positioning.
# This intentionally does not load Ratatui or Crossterm.
require 'io/console'
require_relative 'lib/ratin_field'

TESTS = [
  ['Hebrew niqqud', 'שָׁלוֹם עֲלֵיכֶם, מַה שְּׁלוֹמְךָ?'],
  ['Hebrew punctuation', 'מִי אַתָּה וּמֵאַיִן בָּאתָ?'],
  ['Arabic marks', 'بَتِثُجْ؟'],
  ['Arabic sentence', 'السَّلَامُ عَلَيْكُمْ؟'],
  ['Arabic joining', 'بتثج؟'],
  ['Persian', 'سلام، حال شما چطور است؟'],
  ['Mixed LTR/RTL', 'ABC العربية 123 XYZ؟'],
  ['Mixed Hebrew', 'ABC שָׁלוֹם 123 XYZ?']
].freeze

def visual_clusters(logical_text)
  field = RatinField.new
  field.text = logical_text
  field.editor_visual_layout.map { |item| item[:char].to_s }
end

# Compute FriBidi layouts once; terminal resize only changes where they are drawn.
VISUAL_TESTS = TESTS.map { |label, text| [label, visual_clusters(text)] }.freeze

# These test strings contain only single-cell base characters. Combining marks
# stay inside their grapheme cluster and therefore share the base character's
# explicit terminal-cell position.
def terminal_cells(cluster)
  cluster.match?(/\A\p{M}+\z/) ? 0 : 1
end

def render_direct(rows, columns)
  output = +"\e[2J"

  VISUAL_TESTS.each_with_index do |(label, clusters), index|
    row = index + 1
    break if row > rows

    prefix = "#{label}: "
    output << "\e[#{row};1H#{prefix}"
    column = prefix.length + 1

    clusters.each do |cluster|
      width = terminal_cells(cluster)
      next if width.zero?
      break if column + width - 1 > columns

      # Position every grapheme explicitly instead of relying on sequential
      # terminal advancement between clusters.
      output << "\e[#{row};#{column}H#{cluster}"
      column += width
    end
  end

  output << "\e[#{[rows, 1].max};1H"
  $stdout.write(output)
  $stdout.flush
end

console = IO.console
abort 'Run this test in an interactive terminal.' unless console

begin
  $stdout.write("\e[?25l\e[8l")
  $stdout.flush

  console.raw do
    last_size = nil

    loop do
      # Poll the window size, but redraw only when it actually changes.
      size = console.winsize
      if size != last_size
        render_direct(*size)
        last_size = size
      end

      ready = IO.select([console], nil, nil, 0.1)
      next unless ready

      key = console.getch
      break if key == 'q' || key == "\u0003"
    end
  end
ensure
  $stdout.write("\e[8h\e[0m\e[?25h")
  $stdout.flush
end
