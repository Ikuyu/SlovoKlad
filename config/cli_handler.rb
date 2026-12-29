require 'fileutils'
require 'io/console'
require 'json'
require 'optparse'
require 'shellwords'
require 'stringio'
require 'yaml'
require 'ffi'
require_relative 'verb_language_templates'
require_relative '../lib/ratin_field'
require_relative '../models/provider_credentials_store'

module CliHandler
  def self.options
    @options || {}
  end

  def self.handle_arguments
    # Read metadata and build the options and parser outside the main procedure.
    load_cli_app_info
    @options = default_options
    options = @options

    parser = build_option_parser(options)
    parse_cli_arguments!(parser)
    run_fribidi_self_test! if options[:fribidi_self_test]
    if options[:reset_verb_tables] && options[:import_verb_tables]
      warn "\e[31mError:\e[0m --reset-verb-tables cannot be combined with --import-verb-tables."
      exit(1)
    end
    if options[:verb_table_language_set] && !options[:import_verb_tables] && !options[:fill_and_import_to_deck]
      warn "\e[31mError:\e[0m --language can only be used with --import-verb-tables or --fill-and-import."
      exit(1)
    end
    if options[:fill_and_import_to_deck] && !options[:verb_table_language_set]
      warn "\e[31mError:\e[0m --fill-and-import requires --language LANG."
      exit(1)
    end
    # A persistent worker receives each utterance as a JSON line on stdin.
    cmd = options[:speech_command].to_s
    unless cmd.empty?
      if cmd.start_with?('persistent:')
        if cmd.delete_prefix('persistent:').strip.empty?
          warn "\e[31mError:\e[0m Persistent speech command cannot be empty."
          exit(1)
        end
      else
        begin
          command_args = Shellwords.split(cmd)
        rescue ArgumentError
          warn "\e[31mError:\e[0m Invalid speech command quoting."
          exit(1)
        end

        executable = File.basename(command_args.first.to_s).downcase.sub(/\.exe\z/, '')
        system_voice_command = %w[say espeak espeak-ng].include?(executable)

        if system_voice_command
          unless command_args.include?('{text}') && command_args.include?('{voice}')
            warn "\e[31mError:\e[0m Speech template for 'say', 'espeak', or 'espeak-ng' must include both {text} and {voice}."
            exit(1)
          end
        elsif !command_args.include?('{text}')
          warn "\e[31mError:\e[0m Speech template must include at least {text}."
          exit(1)
        end
      end
    end

    speech_command = options[:speech_command].to_s
    speech_voice = options[:speech_voice].to_s
    # Persistent workers receive their voice in the worker command itself;
    # --speech-voice is only required for command templates using {voice}.
    voice_pair_required = !speech_command.start_with?('persistent:')
    if (speech_command.empty? != speech_voice.empty?) && (voice_pair_required || speech_command.empty?)
      warn "\e[31mError:\e[0m --speech-command and --speech-voice must be used together."
      puts "Type '#{@app_name} --help' for usage."
      exit(1)
    end

    target_file, options[:csv_files] = extract_target_file_and_csv_files(ARGV)

    if options[:fill_and_import_to_deck] && options[:csv_files].length != 1
      warn "\e[31mError:\e[0m --fill-and-import requires a TERMS_FILE (one term per line) followed by the library FILE."
      exit(1)
    end

    # Determine whether a data action was requested and check for the required filename.
    has_data_action = data_action_requested?(options)
    validate_data_action_target!(has_data_action, target_file, options)

    validate_import_library_argument!(options, target_file) unless options[:import_apkg]

    # Validate an existing library file before the TUI or a data action starts.
    validate_existing_library_file!(target_file)

    if has_data_action
      execute_data_action(options, target_file)
      exit(0)
    end

    # If no terminal action was requested, return the filename to app.rb for the TUI.
    target_file
  end

  # Initialiseert alle CLI-opties op hun standaardwaarde.
  private_class_method def self.default_options
    {
      export: nil,
      reset: false,
      dedup: false,
      tree: false,
      import: false,
      import_to: nil,
      import_to_deck: nil,
      import_apkg: false,
      import_verb_tables: false,
      list_verb_tables: false,
      verb_table_language: 'en',
      verb_table_language_set: false,
      reset_verb_tables: false,
      fill_verb_meanings: nil,
      fill_and_import_to_deck: nil,
      generate_context: false,
      configure_services: false,
      apkg_path: nil,
      skip_startup: false,
      russian_title: false,
      speech_command: nil,
      speech_voice: nil,
      speech_lang: nil,
      no_mouse: false,
      no_sounds: false
    }
  end

  # Wrap long option descriptions using the active output terminal width.
  # Continuation lines align with the description column in OptionParser.
  private_class_method def self.wrap_cli_option_description(description, terminal_width, indent:)
    available_width = [terminal_width - indent, 1].max
    words = description.to_s.split(/\s+/).flat_map do |word|
      if word.length > available_width
        word.each_char.each_slice(available_width).map(&:join)
      else
        [word]
      end
    end
    lines = []
    current_line = +''

    words.each do |word|
      if current_line.empty?
        current_line = word
      elsif current_line.length + word.length + 1 <= available_width
        current_line << " " << word
      else
        lines << current_line
        current_line = word
      end
    end
    lines << current_line unless current_line.empty?

    lines.join("\n#{' ' * indent}")
  end

  # Build the option parser from the metadata and shared options hash.
  private_class_method def self.build_option_parser(options)
    terminal_width = begin
      # Prefer the output stream: it reflects the terminal where help is printed.
      output_width = $stdout.winsize.last if $stdout.tty?
      console_width = IO.console&.winsize&.last
      detected_width = output_width.to_i.positive? ? output_width : console_width
      detected_width = ENV['COLUMNS'].to_i if detected_width.to_i < 1
      detected_width.to_i.positive? ? detected_width.to_i : 80
    rescue IOError, SystemCallError
      ENV['COLUMNS'].to_i.positive? ? ENV['COLUMNS'].to_i : 80
    end

    usage_indent = 12
    banner_text = <<~HEREDOC
      #{@app_name} [OPTIONS] [FILE]

      Usage:
        #{@app_name} [FILE]
      #{' ' * usage_indent}#{wrap_cli_option_description('Open a library file.', terminal_width, indent: usage_indent)}

        #{@app_name} --import-verb-tables [--language LANG] FILE
      #{' ' * usage_indent}#{wrap_cli_option_description('Import one bundled verb-table dataset into FILE.', terminal_width, indent: usage_indent)}
      #{' ' * usage_indent}#{wrap_cli_option_description('--language selects the dataset language; omit it for English (en).', terminal_width, indent: usage_indent)}
      #{' ' * usage_indent}#{wrap_cli_option_description('Use --list-verb-tables to see the available language codes.', terminal_width, indent: usage_indent)}
      #{' ' * usage_indent}#{wrap_cli_option_description("There is no 'all' option; import each language separately.", terminal_width, indent: usage_indent)}

        #{@app_name} --import CSV... FILE
      #{' ' * usage_indent}#{wrap_cli_option_description('Import CSV files into a new Source in FILE.', terminal_width, indent: usage_indent)}

        #{@app_name} --import-to INDEX CSV... FILE
      #{' ' * usage_indent}#{wrap_cli_option_description('Import CSV files into an existing Source in FILE.', terminal_width, indent: usage_indent)}

        #{@app_name} --import-to-deck INDEX CSV... FILE
      #{' ' * usage_indent}#{wrap_cli_option_description('Import CSV files into an existing Deck in FILE.', terminal_width, indent: usage_indent)}

        #{@app_name} --fill-and-import INDEX TERMS_FILE --language LANG LIBRARY_FILE
      #{' ' * usage_indent}#{wrap_cli_option_description('Translate terms from a text file (one term per line) into LANG and import them into Deck INDEX.', terminal_width, indent: usage_indent)}
      #{' ' * usage_indent}#{wrap_cli_option_description('--language LANG specifies the target language.', terminal_width, indent: usage_indent)}

      Options:

    HEREDOC

    OptionParser.new do |opts|
      opts.banner = banner_text


      summary_indent_width = 4
      minimum_description_width = 12
      minimum_option_width = ['--import-to INDEX', '--import-to-deck INDEX', '--fill-and-import INDEX', '--import-verb-tables', '--speech-command COMMAND', '--fill-verb-meanings LANG'].map(&:length).max + 1
      summary_width = [[terminal_width - summary_indent_width - minimum_description_width - 1, 29].min, minimum_option_width].max

      opts.summary_indent = ' ' * summary_indent_width
      opts.summary_width = summary_width
      description_indent = summary_indent_width + summary_width + 1

      opts.on('-v', '--version', wrap_cli_option_description('Show version and website information', terminal_width, indent: description_indent)) do
        puts "#{@app_name} v#{@app_version}"
        puts "Website: https://github.com/Ikuyu/#{@app_name}"
        exit(0)
      end

      opts.on('-a', '--about', wrap_cli_option_description('Show application and author information', terminal_width, indent: description_indent)) do
        puts <<~ABOUT
          #{@app_name} – TUI dashboard study aid
          Version #{@app_version}

          Built with Ruby #{@ruby_version}
          Powered by Ratatui Ruby #{@ratatui_ruby_version}

          Copyright (c) #{@app_copyright_year} Edwin H. Jonkvorst.
          All rights reserved.
        ABOUT
        exit(0)
      end

      opts.on('-h', '--help', 'Show this help message') do
        puts opts
        puts <<~FORMATS

          Formats:
              csv                           Comma-separated values
              xml                           Extensible Markup Language
        FORMATS
        exit(0)
      end

      opts.on('-s', '--skip-startup', wrap_cli_option_description('Skip startup screen', terminal_width, indent: description_indent)) do
        options[:skip_startup] = true
      end
      opts.on('--no-mouse', wrap_cli_option_description('Disable mouse capture for this session', terminal_width, indent: description_indent)) do
        options[:no_mouse] = true
      end

      opts.on('--no-sounds', wrap_cli_option_description('Disable non-essential sounds for this session', terminal_width, indent: description_indent)) do
        options[:no_sounds] = true
      end

      opts.on('--speech-command COMMAND',
              wrap_cli_option_description('Speech command using {text}, or persistent:COMMAND for a JSON-lines worker', terminal_width, indent: description_indent)) do |command|
        options[:speech_command] = command
      end

      opts.on('--speech-voice VOICE', wrap_cli_option_description('Name of the voice to use', terminal_width, indent: description_indent)) do |voice|
        options[:speech_voice] = voice
      end

      opts.on('--speech-lang LANG', wrap_cli_option_description('Speech language code (e.g. ru, en, nl)', terminal_width, indent: description_indent)) do |lang|
        options[:speech_lang] = lang
      end

      opts.on('-t', '--tree', wrap_cli_option_description('Print the library tree with Source and Deck indices', terminal_width, indent: description_indent)) do
        options[:tree] = true
      end

      opts.on('-i', '--import', wrap_cli_option_description('Import CSV files into a new Subject/Source/Deck hierarchy. See Usage above.', terminal_width, indent: description_indent)) do
        options[:import] = true
      end

      opts.on('--import-to INDEX', wrap_cli_option_description('Import CSV files into an existing Source. See Usage above.', terminal_width, indent: description_indent)) do |index|
        options[:import] = true
        options[:import_to] = index.to_s.strip
      end

      opts.on('--import-to-deck INDEX', wrap_cli_option_description('Import CSV files into an existing Deck. See Usage above.', terminal_width, indent: description_indent)) do |index|
        options[:import] = true
        options[:import_to_deck] = index.to_s.strip
      end

      opts.on('--fill-and-import INDEX', wrap_cli_option_description('Translate terms and import them into Deck INDEX. See Usage above.', terminal_width, indent: description_indent)) do |index|
        options[:fill_and_import_to_deck] = index.to_s.strip
      end

      opts.on('--list-verb-tables', wrap_cli_option_description('List available bundled verb-table datasets', terminal_width, indent: description_indent)) do
        options[:list_verb_tables] = true
      end

      opts.on('--import-verb-tables', wrap_cli_option_description('Import a bundled dataset; optionally select its language with --language (default: en). See Usage above.', terminal_width, indent: description_indent)) do
        options[:import_verb_tables] = true
      end

      opts.on('--language LANG', wrap_cli_option_description('Target language for --fill-and-import; dataset language for --import-verb-tables', terminal_width, indent: description_indent)) do |language|
        options[:verb_table_language] = language.to_s.strip.downcase
        options[:verb_table_language_set] = true
      end

      opts.on('--reset-verb-tables', wrap_cli_option_description('Delete all verb tables from the library FILE', terminal_width, indent: description_indent)) do
        options[:reset_verb_tables] = true
      end

      opts.on('--fill-verb-meanings LANG', wrap_cli_option_description('Fill missing verb meanings in FILE; LANG is the target language (e.g. nl)', terminal_width, indent: description_indent)) do |lang|
        options[:fill_verb_meanings] = lang.to_s.strip.downcase
      end

      opts.on('--generate-context', wrap_cli_option_description('Use AI to generate 3–10 word example contexts', terminal_width, indent: description_indent)) do
        options[:generate_context] = true
      end

      opts.on('--configure-services', wrap_cli_option_description('Configure Google Translate and Cloudflare service credentials', terminal_width, indent: description_indent)) do
        options[:configure_services] = true
      end

      opts.on('--import-apkg APKG_FILE', wrap_cli_option_description('Import this Anki package into the library FILE', terminal_width, indent: description_indent)) do |file|
        options[:import_apkg] = true
        options[:apkg_path] = File.expand_path(file.to_s.strip.gsub(/["']/, ''), Dir.pwd)
      end

      opts.on('-e', '--export FORMAT', %w[csv xml], wrap_cli_option_description('Export FILE as CSV or XML', terminal_width, indent: description_indent)) do |format|
        options[:export] = format.downcase
      end

      opts.on('-r', '--reset', wrap_cli_option_description('Reset FILE (cannot be undone)', terminal_width, indent: description_indent)) do
        options[:reset] = true
      end

      opts.on('-d', '--dedup', wrap_cli_option_description('Remove duplicate entries from FILE (cannot be undone)', terminal_width, indent: description_indent)) do
        options[:dedup] = true
      end
    end
  end

  # Exercise the exact bundled FriBidi layout path without starting the TUI.
  private_class_method def self.run_fribidi_self_test!
    # The first-run tree contains only these printable ASCII labels. Prove
    # that rendering them never enters the native FriBidi function.
    native_log2vis = FriBidiNative.method(:fribidi_log2vis)
    FriBidiNative.define_singleton_method(:fribidi_log2vis) do |*|
      raise 'Printable ASCII unexpectedly called FriBidi'
    end

    begin
      %w[Subject Source Deck].each do |sample|
        layout = RatinField.app_visual_layout(sample)
        rendered = layout.map { |item| item[:char] }.join
        raise "ASCII tree label was rendered incorrectly: #{sample}" unless rendered == sample
        puts "PASS: ASCII tree label #{sample} bypasses FriBidi"
      end
    ensure
      FriBidiNative.define_singleton_method(:fribidi_log2vis, native_log2vis)
    end

    samples = {
      'Arabic joining and shaping' => 'العَرَبِيَّة',
      'Hebrew right-to-left layout' => 'שלום עולם',
      'Mixed Arabic, Hebrew, and Latin layout' => 'SlovoKlad — שלום — العربية 123'
    }

    samples.each do |label, sample|
      layout = RatinField.app_visual_layout(sample)
      rendered = layout.map { |item| item[:char] }.join
      unless !rendered.empty? && rendered.codepoints.length == sample.codepoints.length
        raise "#{label} returned an invalid visual layout"
      end
      puts "PASS: #{label}"
    end

    puts 'FriBidi Arabic/Hebrew layout self-test passed.'
    exit(0)
  rescue StandardError => e
    warn "FriBidi layout self-test failed: #{e.class}: #{e.message}"
    exit(1)
  end

  # Parse ARGV and show the existing error message for invalid CLI options.
  private_class_method def self.parse_cli_arguments!(parser)
    # Hidden startup branding switch; intentionally omitted from --help for now.
    @options[:russian_title] = true if ARGV.delete('--ru-title')
    @options[:fribidi_self_test] = true if ARGV.delete('--fribidi-self-test')
    parser.parse!(ARGV)
  rescue OptionParser::InvalidOption, OptionParser::MissingArgument, OptionParser::InvalidArgument => e
    warn "\e[31mError:\e[0m #{e.message}"
    puts "Type '#{@app_name} --help' for usage."
    exit(1)
  end

  # Treat the last argument as the library file and keep earlier arguments as CSV paths.
  private_class_method def self.extract_target_file_and_csv_files(argv)
    # Remove empty arguments and whitespace so shell wildcards are handled cleanly.
    remaining_args = argv.map(&:to_s).map(&:strip).reject(&:empty?)
    raw_target = remaining_args.pop.to_s.strip

    [normalize_target_file(raw_target), remaining_args]
  end

  # Normalize the filename, append .json if needed, and resolve the path from the working directory.
  private_class_method def self.normalize_target_file(raw_target)
    return '' if raw_target.empty?

    # Remove quotation marks that may have been included in the filename by mistake.
    clean_target = raw_target.gsub(/["']/, '')
    clean_target = "#{clean_target}.json" if File.extname(clean_target).empty?

    File.expand_path(clean_target, Dir.pwd)
  end

  # Return whether a CLI option requests a data action.
  private_class_method def self.data_action_requested?(options)
    options[:export] ||
      options[:reset] ||
      options[:dedup] ||
      options[:tree] ||
      options[:import] ||
      options[:import_to] ||
      options[:import_to_deck] ||
      options[:import_apkg] ||
      options[:import_verb_tables] ||
      options[:list_verb_tables] ||
      options[:reset_verb_tables] ||
      options[:fill_verb_meanings] ||
      options[:fill_and_import_to_deck] ||
      options[:generate_context] ||
      options[:configure_services]
  end

  private_class_method def self.validate_import_library_argument!(options, target_file)
    # FIREWALL: Skip this CSV check immediately for an APKG import!
    return if options[:import_apkg]

    import_requested =
      options[:import] || options[:import_to] || options[:import_to_deck]

    return unless import_requested
    return if target_file.empty?
    return unless File.extname(target_file).casecmp('.csv').zero?

    warn "\e[31mError:\e[0m Library FILE argument is required for imports."
    puts "Usage: #{@app_name} [OPTIONS] CSV... FILE"
    exit(1)
  end

  # Stop with the existing error message if a data action has no target file.
  private_class_method def self.validate_data_action_target!(has_data_action, target_file, options = {})
    return if options[:list_verb_tables] || options[:configure_services]
    return unless has_data_action && target_file.empty?

    warn "\e[31mError:\e[0m FILE argument is required when performing data actions."
    puts "Usage: #{@app_name} [OPTIONS] [FILE]"
    exit(1)
  end

  private_class_method def self.prepare_data_action_library(options, target_file)
    db = Library.new([])

    target_directory = File.dirname(target_file)
    base_name = File.basename(target_file)

    if File.exist?(target_file)
      open_result = db.open(target_file)
      if open_result.is_a?(StandardError)
        # FIX: Always mask the cryptic JSON error here as well.
        error_msg = if File.zero?(target_file) || open_result.message.include?('end of input')
                      'Empty data file (0 bytes).'
                    else
                      open_result.message
                    end

        warn "\e[31mError:\e[0m #{error_msg}."
        exit(1)
      end
    elsif options[:import] || options[:import_to]
      FileUtils.mkdir_p(target_directory) unless Dir.exist?(target_directory)
      puts "\e[34mNote:\e[0m Creating \"#{base_name}\"."
    else
      warn "\e[31mError:\e[0m File not found: #{base_name}"
      exit(1)
    end

    db
  end

  # Validate an existing library file and stop immediately if its JSON content is invalid.
  private_class_method def self.validate_existing_library_file!(target_file)
    return if target_file.empty? || !File.exist?(target_file)

    unless File.extname(target_file).casecmp('.json').zero?
      warn "\e[31mError:\e[0m The specified file is not a JSON file."
      exit(1)
    end

    test_db = Library.new
    check_result = test_db.open(target_file)
    return unless check_result.is_a?(StandardError)

    error_msg = if check_result.message.start_with?('Invalid SlovoKlad library:')
                  "The specified JSON file is not a valid SlovoKlad library. #{check_result.message}"
                else
                  check_result.message
                end

    warn "\e[31mError:\e[0m #{error_msg}"
    exit(1)
  end

  # Prepare the library: load an existing file or create the import map.
  private_class_method def self.prepare_data_action_library(options, target_file)    db = Library.new([])

    # UPDATED: Determine these values before the branches
    # so base_name is also available in the error message.
    target_directory = File.dirname(target_file)
    base_name = File.basename(target_file)

    if File.exist?(target_file)
      # Load the existing library and preserve the current error handling.
      open_result = db.open(target_file)
      if open_result.is_a?(StandardError)
        warn "\e[31mError:\e[0m #{open_result.message}."
        exit(1)
      end
    elsif options[:import] || options[:import_to]
      FileUtils.mkdir_p(target_directory) unless Dir.exist?(target_directory)
      puts "\e[34mNote:\e[0m Creating \"#{base_name}\"."
    else
      warn "\e[31mError:\e[0m File not found: #{base_name}."
      exit(1)
    end

    db
  end

  private_class_method def self.execute_data_action(options, target_file)
    if options[:list_verb_tables]
      print_available_verb_table_datasets
      return
    end

    if options[:configure_services]
      execute_service_configuration_action
      return
    end

    db = prepare_data_action_library(options, target_file)

    if options[:reset_verb_tables]
      execute_verb_table_reset_action(db, target_file)
      exit(0)
    end

    # When both options are supplied, import the starter tables first so the
    # meaning lookup has existing infinitives to process.
    if options[:import_verb_tables]
      execute_verb_table_import_action(db, target_file, options[:verb_table_language])
      unless options[:fill_verb_meanings] || options[:generate_context]
        exit(0)
      end
    end

    if options[:fill_verb_meanings]
      execute_verb_meaning_fill_action(db, target_file, options[:fill_verb_meanings])
      exit(0)
    end

    if options[:fill_and_import_to_deck]
      execute_fill_and_import_to_deck_action(db, target_file, options[:fill_and_import_to_deck], options[:csv_files].first, options[:verb_table_language])
      exit(0)
    end

    if options[:generate_context]
      execute_context_generation_action(db, target_file)
      exit(0)
    end

    if options[:tree]
      print_library_tree(db)
      exit(0)
    end

    if options[:import] || options[:import_to] || options[:import_to_deck]
      with_cli_spinner("Importing CSV files") do
        execute_import_action(options, db, target_file)
      end
      exit(0)
    end

    if options[:import_apkg]
      with_cli_spinner("Importing Anki package") do
        execute_apkg_import_action(options, db, target_file)
      end
      exit(0)
    end

    # Run the export only when the user supplied the export argument.
    if options[:export]
      with_cli_spinner("Exporting library") do
        execute_export_action(options, db, target_file)
      end
    end

    # Keep the reset logic outside the central dispatcher.
    if options[:reset]
      with_cli_spinner("Resetting study progress") do
        execute_reset_action(db, target_file)
      end
    end

    # Deduplication is the final data task; stop if this option was not selected.
    return unless options[:dedup]

    with_cli_spinner("Removing duplicate cards") do
      execute_dedup_action(db, target_file)
    end
  end

  # Read one y/n key in an interactive terminal; Enter always accepts the default (yes).
  # Fall back to line input when stdin is redirected or piped.
  private_class_method def self.prompt_yes_no(question, default:)
    choices = default ? '[Y/n]' : '[y/N]'
    loop do
      print "#{question} #{choices} "
      $stdout.flush
      answer = if $stdin.tty?
                 $stdin.getch
               else
                 $stdin.gets
               end
      return false unless answer

      answer = answer.to_s.strip.downcase
      puts if $stdin.tty?

      case answer
      when 'y', 'yes' then return true
      when 'n', 'no' then return false
      when '' then return default
      else puts 'Invalid choice.'
      end
    end
  end

  private_class_method def self.read_verb_meaning_choice
    return $stdin.gets unless $stdin.tty?

    key = begin
      $stdin.getch
    rescue Interrupt
      puts "Operation cancelled. #{@app_name} terminated."
      exit(130)
    end

    if key == "\e"
      puts "Operation cancelled. #{@app_name} terminated."
      return nil
    elsif key == "\u0003"
      puts "Operation cancelled. #{@app_name} terminated."
      exit(130)
    end

    print key
    puts
    key
  end

  private_class_method def self.prompt_verb_meaning_route
    loop do
      puts '  1) Cygnet (local)'
      puts '  2) Google Translate (online)'
      print 'Select [1–2]: '
      $stdout.flush
      answer = read_verb_meaning_choice
      return nil if answer.nil?

      answer = answer.to_s.strip.downcase
      return 'cygnet' if answer == '1'
      return 'google' if answer == '2'
      return nil if answer.empty? && !$stdin.tty?

      puts 'Invalid choice.'
    end
  end

  private_class_method def self.prompt_verb_meaning_fill_mode
    loop do
      puts '  1) Fill empty fields only'
      puts '  2) Replace all'
      print 'Select [1–2]: '
      $stdout.flush
      answer = read_verb_meaning_choice
      return nil if answer.nil?

      answer = answer.to_s.strip.downcase
      return :fill_missing if answer == '1'
      return :replace if answer == '2'
      return nil if answer.empty? && !$stdin.tty?

      puts 'Invalid choice.'
    end
  end

  private_class_method def self.confirm_verb_table_reset
    prompt_yes_no(
      "\e[33mWarning:\e[0m This permanently deletes all verb tables and their contents. Other library vocabulary is not affected. Continue?",
      default: true
    )
  end

  private_class_method def self.execute_verb_table_reset_action(db, target_file)
    table_count = Array(db.verb_tables).length
    if table_count.zero?
      puts "\e[33mNote:\e[0m No verb tables were found."
      return
    end

    unless confirm_verb_table_reset
      puts "\e[33mCancelled:\e[0m The library was left unchanged."
      return
    end

    db.verb_tables = []
    db.selected_verb_table_id = nil

    save_result = db.save(target_file)
    if save_result.is_a?(StandardError)
      warn "\e[31mError writing \"#{File.basename(target_file)}\":\e[0m #{save_result.message}"
      exit(1)
    end

    # Clear the remembered table only after the updated library has been saved.
    if defined?(AppConfig) && AppConfig.respond_to?(:settings)
      settings = AppConfig.settings
      settings.last_selected_verb_table_id = nil if settings.respond_to?(:last_selected_verb_table_id=)
      settings.save if settings.respond_to?(:save)
    end

    puts "\e[32mSuccess:\e[0m Removed #{table_count} verb table(s)."
  end

  private_class_method def self.confirm_verb_table_replacement
    prompt_yes_no(
      "\e[33mWarning:\e[0m This replaces all verb tables with the bundled datasets. Verbs you added yourself and manual changes to conjugated forms will be lost. Meanings are kept for verbs with matching infinitives. Other library vocabulary is not affected. Continue?",
      default: true
    )
  end

  private_class_method def self.with_cli_spinner(message)
    return yield unless $stderr.tty? && ENV['TERM'] != 'dumb'

    output_stdout = $stdout
    output_stderr = $stderr
    captured_stdout = StringIO.new
    captured_stderr = StringIO.new
    frames = %w[⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏]
    spinner_color = ENV['NO_COLOR'] ? '' : "\e[36m"
    color_reset = spinner_color.empty? ? '' : "\e[39m"
    running = true
    spinner_rendered = false

    spinner = Thread.new do
      index = 0
      while running
        frame = frames[index % frames.length]
        output_stderr.write("\r#{spinner_color}#{frame}#{color_reset} #{message}")
        output_stderr.flush
        spinner_rendered = true
        index += 1
        sleep 0.1
      end
    end

    # Keep messages produced by the operation out of the spinner line. They
    # are replayed only after the spinner has stopped and its line is cleared.
    $stdout = captured_stdout
    $stderr = captured_stderr
    yield
  ensure
    if spinner
      running = false
      spinner.join
      $stdout = output_stdout
      $stderr = output_stderr
      # A very fast action can finish before the spinner draws its first frame.
      # Only terminate a line when there is actually a spinner line to clear.
      captured_output = captured_stdout.string
      captured_error = captured_stderr.string
      if spinner_rendered
        output_stderr.write("\r\e[2K")
        # Keep the operation's first message on the cleared spinner line.
        # Add a newline only when the operation produced no output.
        output_stderr.write("\n") if captured_output.empty? && captured_error.empty?
        output_stderr.flush
      end
      output_stdout.write(captured_output) unless captured_output.empty?
      output_stderr.write(captured_error) unless captured_error.empty?
      output_stdout.flush
      output_stderr.flush
    end
  end

  private_class_method def self.execute_verb_meaning_fill_action(db, target_file, meaning_language)
    unless meaning_language.match?(/\A[a-z]{2,3}\z/)
      warn "\e[31mError:\e[0m Invalid language code: #{meaning_language.inspect}. Use a 2- or 3-letter code."
      exit(1)
    end

    require_relative '../models/verb_table_meaning_fill_service'
    require_relative '../models/cygnet_verb_meaning_lookup'

    tables = Array(db.verb_tables)
    total = tables.sum { |table| Array(table.verbs).length }
    if total.zero?
      puts "\e[33mNo verbs to process: no verb tables or source forms were found.\e[0m"
      return
    end

    puts "Fill verb meanings (target: #{meaning_language}; #{total} verbs):"
    $stdout.flush

    strategy = prompt_verb_meaning_route
    unless strategy
      return
    end

    if strategy == 'cygnet' && !CygnetVerbMeaningLookup.available?
      if prompt_yes_no('Download Cygnet (about 90 MB)?', default: true)
        with_cli_spinner('Downloading Cygnet database') { CygnetVerbMeaningLookup.download! }
      else
        return
      end
    end

    fill_mode = prompt_verb_meaning_fill_mode
    unless fill_mode
      return
    end

    if fill_mode == :replace && strategy != 'cygnet' &&
       !prompt_yes_no('Replace all existing meanings, including manual entries?', default: false)
      return
    end

    google_config = {}
    if strategy == 'google'
      store = ProviderCredentialsStore.new
      google_config = store.read('google_translate')
      if google_config['mode'].to_s.empty? ||
         (google_config['mode'] == 'cloud_api' && google_config['api_key'].to_s.strip.empty?) ||
         (google_config['mode'] == 'endpoint' && google_config['endpoint'].to_s.strip.empty?)
        google_config = prompt_google_translate_configuration(google_config)
        exit(1) unless google_config
        store.write('google_translate', google_config)
      end
    end

    table_settings_changed = tables.any? { |table| table.meaning_language != meaning_language }
    tables.each { |table| table.meaning_language = meaning_language }

    stats = with_cli_spinner("Filling meanings using #{strategy}") do
      VerbTableMeaningFillService.new(strategy: strategy, google_config: google_config, batch_endpoint_for_single: true, include_sourced_data: fill_mode != :replace)
                                 .fill_many(tables, target_language: meaning_language, replace_existing: fill_mode == :replace)
    end

    if stats[:filled].positive? || table_settings_changed
      puts 'Saving updated library...'
      save_result = db.save(target_file)
      if save_result.is_a?(StandardError)
        warn "\e[31mError writing \"#{File.basename(target_file)}\":\e[0m #{save_result.message}"
        exit(1)
      end
    end

    not_confirmed = [stats[:failed] - stats[:retry_later], 0].max
    outcome_label = strategy == 'cygnet' ? 'no verb-to-verb match' : 'not confirmed'
    puts "Finished: processed #{total} verb(s); updated #{stats[:filled]}; kept #{stats[:skipped]} existing meaning(s); #{outcome_label} #{not_confirmed}; retry later #{stats[:retry_later]}."
  end

  private_class_method def self.execute_fill_and_import_to_deck_action(db, target_file, deck_index, terms_file, target_language)
    unless deck_index.to_s.match?(/\A\d+\z/) && deck_index.to_i.positive?
      warn "\e[31mError:\e[0m A valid Deck index is required."
      exit(1)
    end

    terms_path = File.expand_path(terms_file.to_s, Dir.pwd)
    unless File.file?(terms_path)
      warn "\e[31mError:\e[0m Terms file not found: #{terms_file}"
      exit(1)
    end

    terms = File.readlines(terms_path, encoding: 'UTF-8').map(&:strip).reject(&:empty?).uniq { |term| term.downcase }
    if terms.length < 5
      warn "\e[31mError:\e[0m At least 5 terms are required in the text file; found #{terms.length}. No meanings were fetched and the Deck was not changed."
      exit(1)
    end

    unless target_language.to_s.match?(/\A[a-z]{2,3}\z/)
      warn "\e[31mError:\e[0m A valid target language is required with --language (2- or 3-letter code)."
      exit(1)
    end

    target_deck = resolve_import_target_deck(deck_index, db)
    existing_cards = Array(target_deck.cards).to_h { |card| [card.term.to_s.strip.downcase, card] }
    # This workflow is additive only: never translate into or modify an existing card.
    terms_to_translate = terms.reject { |term| existing_cards.key?(term.downcase) }
    already_in_deck = terms.length - terms_to_translate.length
    if terms_to_translate.empty?
      puts "Finished:"
      puts "- Terms already in Deck: #{already_in_deck}"
      puts "- New cards created with meanings: 0"
      return
    end
    require_relative '../models/google_translate_deck_language_detector'
    require_relative '../models/google_translate_verb_meaning_lookup'

    source_language = with_cli_spinner("Detecting source language") do
      GoogleTranslateDeckLanguageDetector.new.detect_language(terms: terms.first(10))
    end
    unless source_language
      warn "\e[31mError:\e[0m Could not reliably detect the source language. No meanings were fetched and the Deck was not changed."
      exit(1)
    end

    store = ProviderCredentialsStore.new
    google_config = store.read('google_translate')
    if google_config['mode'].to_s.empty? ||
       (google_config['mode'] == 'cloud_api' && google_config['api_key'].to_s.strip.empty?) ||
       (google_config['mode'] == 'endpoint' && google_config['endpoint'].to_s.strip.empty?)
      google_config = prompt_google_translate_configuration(google_config)
      exit(1) unless google_config
      store.write('google_translate', google_config)
    end

    lookup = GoogleTranslateVerbMeaningLookup.new(
      provider: google_config['mode'],
      api_key: google_config['api_key'],
      batch_endpoint: google_config['endpoint'].to_s.empty? ?
        GoogleTranslateVerbMeaningLookup::BATCH_ENDPOINT : google_config['endpoint'],
      batch_endpoint_for_single: true
    )
    requests = terms_to_translate.map do |term|
      { language: source_language, text: term, target_language: target_language }
    end
    results = with_cli_spinner("Fetching #{terms_to_translate.length} meaning(s)") do
      lookup.translate_texts(requests)
    end

    imported = 0
    missing = 0
    retry_later = 0
    results.each_with_index do |result, index|
      term = terms_to_translate[index]
      meaning = result && result[:meaning].to_s.strip
      if meaning.empty?
        if result && result[:retryable]
          retry_later += 1
        else
          missing += 1
        end
        next
      end

      # Existing terms were filtered out before translation; only append new cards.
      target_deck.cards ||= []
      target_deck.cards << Card.new(term, nil, meaning)
      imported += 1
    end

    if imported.positive?
      save_result = db.save(target_file)
      if save_result.is_a?(StandardError)
        warn "\e[31mError writing \"#{File.basename(target_file)}\":\e[0m #{save_result.message}"
        exit(1)
      end
    end

    puts "Finished:"
    puts "- Terms already in Deck: #{already_in_deck}"
    puts "- New cards created with meanings: #{imported}"
    puts "- Meanings unavailable: #{missing}" if missing.positive?
    puts "- Retry later: #{retry_later}" if retry_later.positive?
  end

  private_class_method def self.execute_context_generation_action(db, target_file)
    require_relative '../models/cloudflare_ai_context_generator'
    require_relative '../models/deck_context_generation_service'

    cards = Array(db.subjects).flat_map do |subject|
      Array(subject.sources).flat_map do |source|
        Array(source.decks).flat_map { |deck| Array(deck.cards) }
      end
    end
    existing_count = cards.count { |card| !card.context.to_s.strip.empty? }
    missing_count = cards.length - existing_count
    overwrite_existing = false

    if existing_count.positive?
      overwrite_existing = prompt_yes_no(
        'Overwrite ALL existing contexts with newly generated ones?',
        default: true
      )
    end

    if missing_count.zero? && !overwrite_existing
      puts 'AI context generation finished: no missing contexts found.'
      return
    end

    credentials = ProviderCredentialsStore.new.read('cloudflare')
    account_id = ENV['CLOUDFLARE_ACCOUNT_ID'].to_s.strip.empty? ? credentials['account_id'] : ENV['CLOUDFLARE_ACCOUNT_ID']
    api_token = ENV['CLOUDFLARE_API_TOKEN'].to_s.strip.empty? ? credentials['api_token'] : ENV['CLOUDFLARE_API_TOKEN']
    if account_id.to_s.strip.empty? || api_token.to_s.strip.empty?
      account_id, api_token = prompt_cloudflare_credentials
      exit(1) unless account_id && api_token
      ProviderCredentialsStore.new.write('cloudflare', account_id: account_id, api_token: api_token)
    end

    generator = CloudflareAiContextGenerator.new(account_id: account_id, api_token: api_token)
    service = DeckContextGenerationService.new(context_generator: generator)
    puts 'Generating contexts with AI. This might take a while, especially for large decks.'
    puts 'Please note: AI can make mistakes. Generated contexts may contain errors or be written in the wrong language.'
    puts 'Review the results before using them.'
    stats = with_cli_spinner('Generating contexts with AI') do
      service.generate_library(db, overwrite_existing: overwrite_existing)
    end

    if stats[:contexts_generated].positive? || stats[:contexts_overwritten].positive?
      save_result = db.save(target_file)
      if save_result.is_a?(StandardError)
        warn "\e[31mError writing \"#{File.basename(target_file)}\":\e[0m #{save_result.message}"
        exit(1)
      end
    end

    puts 'AI CONTEXT GENERATION — RESULTS'
    puts
    puts 'DECKS'
    puts format('  %-34s %8d', 'Generated', stats[:processed_decks])
    puts format('  %-34s %8d', 'Empty', stats[:empty_decks_skipped])
    puts format('  %-34s %8d', 'Language undetermined', stats[:language_undetermined])
    puts
    puts 'CONTEXTS'
    puts format('  %-34s %8d', 'Generated', stats[:contexts_generated])
    puts format('  %-34s %8d', 'Overwritten', stats[:contexts_overwritten])
    puts format('  %-34s %8d', 'Kept existing', stats[:contexts_already_present])
    failure_reasons = stats[:generation_errors].to_a.first(3).map do |message|
      message.to_s
             .sub(/\\AAI contexts rejected:\\s*/i, '')
             .gsub(/(\d+) too short(?: \(\d+ words?\))?/i, '\\1 < 3 words')
    end
    failed_label = failure_reasons.empty? ? 'Failed' : "Failed (#{failure_reasons.join('; ')})"
    puts format('  %-34s %8d', failed_label, stats[:generation_failed])
    puts
    puts 'OTHER'
    puts format('  %-34s %8d', 'Decks skipped (quota)', stats[:decks_skipped_after_quota])
    if stats[:quota_exhausted]
      warn 'Cloudflare AI daily quota was exhausted; remaining contexts were left unchanged.'
    end
  end

  private_class_method def self.prompt_google_translate_configuration(existing = {}, selected_choice: nil)
    default_endpoint = GoogleTranslateVerbMeaningLookup::BATCH_ENDPOINT
    saved_endpoint = existing['endpoint'].to_s.strip
    custom_endpoint = saved_endpoint.empty? || saved_endpoint == default_endpoint ? nil : saved_endpoint

    puts 'Choose the translation service for verb meanings:'
    puts '  1) Google Cloud Translation API (API key; Google Cloud billing required)'
    puts "  2) Google Translate public endpoint (#{default_endpoint})"
    puts '  3) Custom Google Translate-compatible endpoint'
    default_choice = if existing['mode'] == 'cloud_api'
                       '1'
                     elsif custom_endpoint
                       '3'
                     else
                       '2'
                     end
    choice = selected_choice
    unless choice
      print "Select [1–3] (default: #{default_choice}): "
      $stdout.flush
      choice = $stdin.gets.to_s.strip
      choice = default_choice if choice.empty?
    end

    case choice
    when '1'
      puts 'Google Cloud Translation API requires a Google Cloud project with billing enabled.'
      api_key, changed = prompt_saved_credential('Google Cloud Translation API key', existing['api_key'], secret: true)
      return nil if !changed && api_key.to_s.empty?

      { 'mode' => 'cloud_api', 'api_key' => api_key.to_s, 'endpoint' => '' }
    when '2'
      { 'mode' => 'endpoint', 'api_key' => '', 'endpoint' => default_endpoint }
    when '3'
      endpoint = custom_endpoint
      if endpoint
        puts "Current custom endpoint: #{endpoint}"
        unless prompt_yes_no('Keep existing endpoint?', default: true)
          print 'New Google Translate-compatible batch endpoint URL (leave empty to remove): '
          $stdout.flush
          entered = $stdin.gets.to_s.strip
          if entered.empty?
            endpoint = nil if prompt_yes_no('Remove saved custom endpoint?', default: false)
          else
            endpoint = entered
          end
        end
      else
        print 'Google Translate-compatible batch endpoint URL: '
        $stdout.flush
        endpoint = $stdin.gets.to_s.strip
      end
      return nil if endpoint && !endpoint.match?(/\Ahttps?:\/\//i)

      { 'mode' => endpoint ? 'endpoint' : '', 'api_key' => '', 'endpoint' => endpoint.to_s }
    else
      puts 'Invalid service selection; configuration was not changed.'
      nil
    end
  end

  private_class_method def self.execute_service_configuration_action
    require_relative '../models/google_translate_verb_meaning_lookup'
    store = ProviderCredentialsStore.new
    google_config = store.read('google_translate')
    cloudflare_config = store.read('cloudflare')

    puts 'Choose the service to configure:'
    puts '  1) Google Cloud Translation API'
    puts '  2) Google Translate public (default) endpoint'
    puts '  3) Custom Google Translate-compatible endpoint'
    puts '  4) Cloudflare AI credentials'
    puts '  5) Exit'

    choice = nil
    loop do
      print 'Select [1–5]: '
      $stdout.flush
      input = if $stdin.tty?
                 $stdin.getch.tap do |key|
                   print key
                   puts
                 end
               else
                 $stdin.gets
               end
      unless input
        puts 'Input closed; leaving service configuration.'
        return
      end

      choice = input.strip
      break if %w[1 2 3 4 5].include?(choice)

      puts 'Invalid selection. Please choose a number between 1 and 5.'
    end

    if choice == '5'
      puts 'Leaving service configuration; no settings were changed.'
      return
    elsif %w[1 2 3].include?(choice)
      updated = prompt_google_translate_configuration(google_config, selected_choice: choice)
      if updated
        store.write('google_translate', updated)
        puts 'Google Translate settings saved.'
      else
        puts 'Google Translate settings were not changed.'
      end
    elsif choice == '4'
      account_id, api_token, changed = prompt_cloudflare_credentials(cloudflare_config)
      if changed
        store.write('cloudflare', account_id: account_id.to_s, api_token: api_token.to_s)
        puts 'Cloudflare AI credentials saved.'
      else
        puts 'Cloudflare AI credentials were not changed.'
      end
    else
      puts 'Invalid service selection; no settings were changed.'
    end
  end

  private_class_method def self.prompt_cloudflare_credentials(existing = {})
    puts 'Cloudflare AI service credentials:'
    account_id, account_changed = prompt_saved_credential('Cloudflare Account ID', existing['account_id'])
    api_token, token_changed = prompt_saved_credential('Cloudflare API token', existing['api_token'], secret: true)
    [account_id, api_token, account_changed || token_changed]
  end

  private_class_method def self.prompt_saved_credential(label, current_value, secret: false)
    current_value = current_value.to_s
    if current_value.empty?
      print "#{label}: "
      $stdout.flush
      value = read_credential_input(secret: secret)
      return [value.empty? ? nil : value, !value.empty?]
    end

    puts "#{label}: #{secret ? '•••••••• (saved)' : current_value}"
    return [current_value, false] if prompt_yes_no('Keep existing value?', default: true)

    print "New #{label} (leave empty to remove): "
    $stdout.flush
    value = read_credential_input(secret: secret)
    return [value, true] unless value.empty?

    return [current_value, false] unless prompt_yes_no("Remove saved #{label}?", default: false)

    [nil, true]
  end

  private_class_method def self.read_credential_input(secret: false)
    if secret && $stdin.tty?
      $stdin.noecho(&:gets).to_s.strip.tap { puts }
    else      $stdin.gets.to_s.strip
    end
  end

  private_class_method def self.save_unconfirmed_verb_meaning_diagnostics(entries, path: File.join(Dir.home, '.cache', 'slovoklad', 'unconfirmed_verb_meanings.json'))
    return nil if entries.empty?

    FileUtils.mkdir_p(File.dirname(path))
    temporary_path = "#{path}.tmp"
    File.write(temporary_path, JSON.pretty_generate(entries), encoding: 'UTF-8')
    File.rename(temporary_path, path)
    path
  rescue SystemCallError
    nil
  end

  private_class_method def self.print_available_verb_table_datasets
    puts 'Available verb-table datasets:'
    VerbLanguageTemplates.supported_languages.each do |language|
      template = VerbLanguageTemplates.fetch(language)
      next unless template

      puts "  ▪ #{language} (#{template[:language_name]})"
    end
  end

  private_class_method def self.execute_verb_table_import_action(db, target_file, language = 'en')
    normalized_language = language.to_s.strip.downcase
    unless VerbLanguageTemplates.supported?(normalized_language)
      supported = VerbLanguageTemplates.supported_languages.join(', ')
      warn "\e[31mError:\e[0m Unsupported verb-table language: #{normalized_language.inspect}. Supported languages: #{supported}."
      exit(1)
    end

    begin
      table, changed_count, created = with_cli_spinner("Importing #{normalized_language} verb table") do
        db.import_verb_table_dataset(normalized_language)
      end
    rescue StandardError => e
      warn "\e[31mError importing #{normalized_language} verb table:\e[0m #{e.message}"
      exit(1)
    end

    save_result = db.save(target_file)
    if save_result.is_a?(StandardError)
      warn "\e[31mError writing \"#{File.basename(target_file)}\":\e[0m #{save_result.message}"
      exit(1)
    end

    action = created ? 'Created' : 'Updated'
    puts "\e[32mSuccess:\e[0m #{action} #{normalized_language} verb table; #{changed_count} dataset item(s) added or completed (#{Array(table.verbs).length} verbs total)."
  end

  private_class_method def self.execute_apkg_import_action(options, db, target_file)
    apkg_file = options[:apkg_path]

    if apkg_file.nil? || apkg_file.empty?
      warn "\e[31mError:\e[0m APKG file path is required. Use --import-apkg FILE."
      exit(1)
    elsif !File.file?(apkg_file)
      warn "\e[31mError:\e[0m The specified APKG file was not found: #{apkg_file}"
      exit(1)
    end

    result = db.import_apkg(apkg_file)

    if result.is_a?(StandardError)
      warn "\e[31mError parsing APKG:\e[0m #{result.message}"
      exit(1)
    else
      cards_imported, decks_imported = result

      if cards_imported.to_i.positive?
        db.save(target_file)

        # FIXED: The 'into X decks' phrasing has now been added correctly.
        puts "\e[32mSuccess:\e[0m #{cards_imported} cards successfully imported into #{decks_imported} decks inside \"#{File.basename(target_file)}\"."
      else
        warn "\e[33mWarning:\e[0m No valid flashcard definitions extracted from package."
      end
    end
  end

  # Find an existing deck by the index displayed by print_library_tree.
  private_class_method def self.resolve_import_target_deck(target_input, db)
    unless target_input.to_s.match?(/\A\d+\z/) && target_input.to_i.positive?
      warn "\e[31mError:\e[0m Invalid Deck index: #{target_input}"
      exit(1)
    end

    target_idx = target_input.to_i
    current_idx = 0

    db.subjects.each do |subject|
      subject.sources.each do |source|
        source.decks.each do |deck|
          current_idx += 1
          return deck if current_idx == target_idx
        end
      end
    end

    warn "\e[31mError:\e[0m Deck index [#{target_idx}] not found in library tree."
    exit(1)
  end

  # Coordinate CSV import: find files, determine the target Source, import, and save.
  private_class_method def self.execute_import_action(options, db, target_file)
    target_deck = nil
    target_source = nil

    if options[:import_to_deck]
      target_deck =
        resolve_import_target_deck(options[:import_to_deck], db)
    elsif options[:import_to]
      # This index validation does not use the CSV list.
      target_source =
        resolve_import_target_source(options[:import_to], [], db)
    end

    raw_csv_list = options[:csv_files] || []
    if raw_csv_list.empty?
      warn "\e[31mError:\e[0m No CSV file(s) found or specified for import."
      exit(1)
    end

    csv_list = expand_import_csv_list(raw_csv_list)

    if options[:import_to_deck]
      target_subject = db.subjects.find do |subject|
        subject.sources.any? do |source|
          source.decks.any? { |deck| deck.equal?(target_deck) }
        end
      end

      unless target_subject
        warn "\e[31mError:\e[0m Could not find the Subject for the import Deck."
        exit(1)
      end

      target_source = target_subject.sources.find do |source|
        source.decks.any? { |deck| deck.equal?(target_deck) }
      end

      unless target_source
        warn "\e[31mError:\e[0m Could not find the Source for the import Deck."
        exit(1)
      end

      total_cards_imported =
        import_csv_files_into_deck(csv_list, target_deck)

      puts "\e[32mSuccess:\e[0m #{total_cards_imported} cards successfully imported into: " \
           "#{target_subject.name} > #{target_source.name} > #{target_deck.name}"

      save_imported_library(db, target_file, total_cards_imported)
      return
    end

    # Keep the existing Source route; use the Source found earlier.
    target_source ||= resolve_import_target_source(options[:import_to], csv_list, db)

    target_subject = db.subjects.find do |subject|
      subject.sources.any? { |source| source.equal?(target_source) }
    end

    unless target_subject
      warn "\e[31mError:\e[0m Could not find the Subject for the import Source."
      exit(1)
    end

    total_cards_imported, decks_imported =
      import_csv_files(csv_list, target_source)

    report_import_results(
      db,
      target_file,
      total_cards_imported,
      decks_imported
    )
  end

  private_class_method def self.import_csv_files_into_deck(csv_list, target_deck)
    total_cards_imported = 0

    csv_list.each do |csv_file|
      next unless File.exist?(csv_file)

      result = target_deck.import_csv(csv_file)

      if result.is_a?(StandardError)
        warn "\e[31mError processing #{csv_file}:\e[0m #{result.message}"
      else
        total_cards_imported += result.to_i
      end
    end

    total_cards_imported
  end

  private_class_method def self.save_imported_library(db, target_file, total_cards_imported)
    if total_cards_imported.positive?
      save_result = db.save(target_file)

      if save_result.is_a?(StandardError)
      warn "\e[31mError writing \"#{File.basename(target_file)}\":\e[0m #{save_result.message}"
        exit(1)
      end
    else
      warn "\e[33mWarning:\e[0m Invalid records found inside the CSV files."
    end
  end

  private_class_method def self.expand_import_csv_list(raw_csv_list)
    csv_list = []
    unmatched = []

    raw_csv_list.each do |path|
      matches = Dir.glob(path)
      unmatched << path if matches.empty?      csv_list.concat(matches)
    end

    csv_list.uniq!
    csv_list.sort_by! do |path|
      path.to_s.downcase.gsub(/\d+/) do |digits|
        digits.to_i.to_s.rjust(6, '0')
      end
    end

    if csv_list.empty?
      warn "\e[31mError:\e[0m No matching CSV files found at path: #{raw_csv_list.join(', ')}"
      exit(1)
    end

    # Show warnings only if CSV files were found.
    unmatched.each do |path|
      warn "\e[33mWarning:\e[0m No matching CSV file: #{File.basename(path)}"
    end

    csv_list
  end

  # Choose an existing Source by index or create a new Subject/Source pair.
  private_class_method def self.resolve_import_target_source(target_input, csv_list, db)
    input = target_input.to_s.strip

    if input.empty?
      # Take the first valid CSV file from the list.
      first_valid_file = csv_list.find { |file| File.exist?(file) }

      if first_valid_file
        # Get the absolute path of the folder containing the CSV.
        absolute_dir_path = File.dirname(File.absolute_path(first_valid_file))

        # 'Turkish' (the subfolder) remains the parent SUBJECT.
        subject_name = File.basename(absolute_dir_path).to_s.strip.capitalize
      else
        subject_name = 'New Subject'
      end

      subject_name = 'New Subject' if subject_name.empty? || subject_name.include?('*')

      # FIX: The source name is now always set to "CSV".
      source_name = 'CSV'

      # Check whether this Subject already exists in the database.
      existing_subject = db.subjects.find { |sub| sub.name.to_s.downcase == subject_name.downcase }

      if existing_subject
        # The Subject already exists; create only the new Source inside it.
        target_source = Source.new(source_name, [])
        existing_subject.sources << target_source
        return target_source
      else
        # New branch: create both the Subject and the Source.
        new_subject = Subject.new(subject_name, [])
        target_source = Source.new(source_name, [])
        new_subject.sources << target_source
        db.subjects << new_subject
        return target_source
      end
    end

    unless input.match?(/\A\d+\z/) && input.to_i.positive?
      warn "\e[31mError:\e[0m Invalid Source index: #{input}"
      exit(1)
    end

    target_idx = input.to_i
    current_idx = 0

    db.subjects.each do |subject|
      subject.sources.each do |source|
        current_idx += 1
        return source if current_idx == target_idx
      end
    end

    warn "\e[31mError:\e[0m Source index [#{target_idx}] not found in library tree."
    exit(1)
  end

  # Import CSV files as sequential Imported decks and return the totals.
  private_class_method def self.import_csv_files(csv_list, target_source)
    total_cards_imported = 0
    decks_imported = 0

    # Continue after the highest existing Imported number to avoid repeating names.
    existing_numbers = target_source.decks.map do |deck|
      deck.name.to_s.match(/\AImported\s+(\d+)\z/i) { |match| match[1].to_i }
    end.compact
    next_deck_number = existing_numbers.any? ? existing_numbers.max + 1 : 1

    csv_list.each do |csv_file|
      next unless File.exist?(csv_file)

      new_deck = Deck.new("Imported #{next_deck_number}", [])
      import_count = new_deck.import_csv(csv_file)

      if import_count.is_a?(StandardError)
        warn "\e[31mError processing #{csv_file}:\e[0m #{import_count.message}"
      elsif import_count.to_i > 0
        target_source.decks << new_deck
        decks_imported += 1
        next_deck_number += 1
        total_cards_imported += import_count.to_i
      end
    end

    [total_cards_imported, decks_imported]
  end

  # Save the library after successful imports and show the result to the user.
  private_class_method def self.report_import_results(db, target_file, total_cards_imported, decks_imported)
    base_name = File.basename(target_file)
    if total_cards_imported > 0
      save_result = db.save(target_file)
      if save_result.is_a?(StandardError)
        warn "\e[31mError writing \"#{base_name}\":\e[0m #{save_result.message}"
        exit(1)
      end

      puts "\e[32mSuccess:\e[0m #{decks_imported} decks (#{total_cards_imported} cards) successfully imported into \"#{base_name}\"."
    else
      warn "\e[33mWarning:\e[0m Invalid records found inside the CSV files."
    end
  end

  # Print the subject, source, and deck structure with continuous Source indices.
  private_class_method def self.print_library_tree(db)
    source_index = 0
    deck_index = 0

    cli_text = lambda do |value|
      text = value.to_s
      next text if text.empty?

      # Use the same FriBidi layout as the TUI.
      # Store the grapheme clusters in visual order.
      RatinField.app_visual_layout(text)
                .map { |item| item[:char] }
                .join
    end

    # Let the application manage the bidi order.
    $stdout.write("\e[8l")
    $stdout.flush

    begin
      db.subjects.each do |subject|
        puts "\e[1;35mSubject:\e[0m #{cli_text.call(subject.name)}"

        subject.sources.each do |source|
          source_index += 1

          puts "   \e[2m[#{source_index}]\e[0m " \
               "\e[0;33mSource:\e[0m #{cli_text.call(source.name)}"

          source.decks.each do |deck|
            deck_index += 1
            card_count = deck.cards ? deck.cards.length : 0

            puts "     \e[2m[#{deck_index}]\e[0m " \
                 "\e[0;32mDeck:\e[0m #{cli_text.call(deck.name)} " \
                 "\e[2m(#{card_count} cards)\e[0m"
          end
        end
      end
    ensure
      # Restore the terminal bidi processing.
      $stdout.write("\e[8h")
      $stdout.flush
    end
  end

  # Export the archive and report an error or the name of the created archive.
  private_class_method def self.execute_export_action(options, db, target_file)
    result = db.execute_tar_bulk_export(
      options[:export],
      true,
      '',
      source_filename: target_file
    )
    base_name = File.basename(target_file)
    if result.is_a?(StandardError)
      warn "\e[31mError:\e[0m Could not export \"#{base_name}\": #{result.message}" # TODO
      exit(1)
    else
      archive_name = File.basename(result[:archive_path] || "#{base_name}.tar.gz")
      puts "\e[32mSuccess:\e[0m Exported: #{archive_name}"
    end
  end

  # Reset all decks and count only cards recorded as memorized.
  private_class_method def self.execute_reset_action(db, target_file)
    total_reset_cards = 0
    any_deck_found = false

    db.subjects.each do |subject|
      next if subject.sources.nil?

      subject.sources.each do |source|
        next if source.decks.nil?

        source.decks.each do |deck|
          next if deck.cards.nil? || deck.cards.empty?

          any_deck_found = true
          deck.cards.each do |card|
            next unless card.respond_to?(:study)

            val = card.study
            is_memorized = val == false || val.to_s.strip.downcase == 'false' || val == :false
            total_reset_cards += 1 if is_memorized
          end

          # Use the existing deck reset to actually reset the cards.
          deck.reset
        end
      end
    end

    if !any_deck_found || total_reset_cards.zero?
      warn "\e[33mWarning:\e[0m Nothing to reset."    else
      db.save(target_file)
      puts "\e[32mSuccess:\e[0m Reset #{total_reset_cards} card(s)."
    end
  end

  # Remove duplicates per deck and save the library only if something changed.
  private_class_method def self.execute_dedup_action(db, target_file)
    total_duplicates_removed = 0

    db.subjects.each do |subject|
      next if subject.sources.nil?

      subject.sources.each do |source|
        next if source.decks.nil?

        source.decks.each do |deck|
          total_duplicates_removed += deck.remove_duplicates! if deck.cards && deck.respond_to?(:remove_duplicates!)
        end
      end
    end

    if total_duplicates_removed.zero?
      warn "\e[33mWarning:\e[0m No duplicates found."
    else
      db.save(target_file)
      puts "\e[32mSuccess:\e[0m Removed #{total_duplicates_removed} duplicate(s)."
    end
  end

  # Leest optionele applicatiemetadata en b उद्योग kogelvrij in module-instantievariabelen
  private_class_method def self.load_cli_app_info
    app_info_path = File.join(__dir__, '..', 'app_info.yml')

    app_info = YAML.safe_load(
      File.read(app_info_path),
      permitted_classes: [],
      aliases: false
    ) || {}

    @app_name           = app_info.fetch('app_name')
    @app_version        = app_info.fetch('app_version')
    @app_copyright_year = app_info.fetch('app_copyright_year')

    @ruby_version = RUBY_VERSION
    @ratatui_ruby_version = Gem.loaded_specs.fetch('ratatui_ruby').version.to_s

    app_info
  end
end