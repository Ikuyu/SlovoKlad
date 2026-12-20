# One-shot diagnostics. Enable before launching with SLOVOKLAD_BOOT_DIAGNOSTICS=1.
# This intentionally exits before loading the TUI or touching user data.
if ENV['SLOVOKLAD_BOOT_DIAGNOSTICS'] == '1'
  require 'digest'
  require 'yaml'
  require 'json'
  require 'rbconfig'
  require 'etc'
  require 'socket'
  require 'time'

  warn '========== SLOVOKLAD BOOT DIAGNOSTICS BEGIN =========='
  warn 'diagnostic_schema=2'
  warn "timestamp_utc=#{Time.now.utc.iso8601 rescue Time.now.utc.to_s}"
  warn "pid=#{Process.pid} ppid=#{Process.ppid}"
  warn "uid=#{Process.uid} euid=#{Process.euid} gid=#{Process.gid} egid=#{Process.egid}"
  warn "hostname=#{Socket.gethostname.inspect}"
  warn "cwd=#{Dir.pwd.inspect}"
  warn "$0=#{$0.inspect} executable=#{RbConfig.ruby.inspect}"
  warn "ruby_engine=#{defined?(RUBY_ENGINE) ? RUBY_ENGINE : 'unknown'} ruby_version=#{RUBY_VERSION}"
  warn "ruby_patchlevel=#{RUBY_PATCHLEVEL} ruby_revision=#{defined?(RUBY_REVISION) ? RUBY_REVISION : 'unknown'}"
  warn "ruby_platform=#{RUBY_PLATFORM} host_cpu=#{RbConfig::CONFIG['host_cpu']} host_os=#{RbConfig::CONFIG['host_os']}"
  warn "ruby_description=#{RUBY_DESCRIPTION.inspect}"
  warn "ruby_config_arch=#{RbConfig::CONFIG['arch'].inspect}"
  warn "ruby_prefix=#{RbConfig::CONFIG['prefix'].inspect}"
  warn "ruby_gem_path=#{Gem.path.inspect}" if defined?(Gem)
  warn "load_path=#{$LOAD_PATH.inspect}"

  info_path = File.join(__dir__, 'app_info.yml')
  app_info = begin
    YAML.safe_load(File.read(info_path), permitted_classes: [], aliases: false) || {}
  rescue StandardError => e
    { 'diagnostic_error' => "#{e.class}: #{e.message}" }
  end
  app_version = app_info['app_version'].to_s
  build_info_path = File.join(__dir__, 'slovoklad-build-info.json')
  build_info = begin
    JSON.parse(File.read(build_info_path))
  rescue StandardError => e
    { 'diagnostic_error' => "#{e.class}: #{e.message}" }
  end
  warn "app_info=#{app_info.inspect}"
  warn "app_version=#{app_version.empty? ? 'UNKNOWN' : app_version}"
  warn "embedded_build_info=#{build_info.inspect}"
  build_number = build_info['build_number'].to_s.strip
  build_number = ENV['SLOVOKLAD_BUILD_NUMBER'].to_s.strip if build_number.empty?
  build_number = "source-#{Digest::SHA256.file(__FILE__).hexdigest[0, 12]}" if build_number.empty?
  warn "build_number=#{build_number}"

  fingerprint_files = %w[app.rb app_info.yml slovoklad-build-info.json]
  fingerprint = Digest::SHA256.new
  fingerprint_files.each do |relative|
    absolute = File.join(__dir__, relative)
    if File.file?(absolute)
      file_digest = Digest::SHA256.file(absolute).hexdigest
      fingerprint.update(relative)
      fingerprint.update(file_digest)
      stat = File.stat(absolute)
      warn "file=#{relative} size=#{stat.size} mtime_utc=#{stat.mtime.utc.iso8601} sha256=#{file_digest}"
    else
      warn "file=#{relative} MISSING"
    end
  end
  warn "build_fingerprint_sha256=#{fingerprint.hexdigest}"
  warn "entrypoint_realpath=#{File.realpath(__FILE__) rescue __FILE__}"
  warn "app_root_realpath=#{File.realpath(__dir__) rescue __dir__}"

  %w[HOME USER LOGNAME SHELL PWD TMPDIR TEMP TMP PATH TERM COLORTERM TERM_PROGRAM TERM_PROGRAM_VERSION
     TEBAKO_RUNTIME_LAZY TEBAKO_OFFLINE TEBAKO_CACHE_DIR TEBAKO_HOME TEBAKO_RUNTIME
     TEBAKO_PACKAGE TEBAKO_PACKAGE_NAME TEBAKO_PAYLOAD TEBAKO_PAYLOAD_ID
     SLOVOKLAD_BUILD_NUMBER SLOVOKLAD_BUILD_COMMIT SLOVOKLAD_BOOT_DIAGNOSTICS
     RUBYOPT RUBYLIB GEM_HOME GEM_PATH BUNDLE_GEMFILE].each do |key|
    warn "env.#{key}=#{ENV[key].inspect}"
  end
  ENV.keys.grep(/\A(?:TEBAKO|SLOVOKLAD|RUBY|GEM|BUNDLE)_/).sort.each do |key|
    next if %w[TEBAKO_RUNTIME_LAZY TEBAKO_OFFLINE TEBAKO_CACHE_DIR TEBAKO_HOME
               SLOVOKLAD_BUILD_NUMBER SLOVOKLAD_BUILD_COMMIT SLOVOKLAD_BOOT_DIAGNOSTICS
               RUBYOPT RUBYLIB GEM_HOME GEM_PATH BUNDLE_GEMFILE].include?(key)
    next if key.match?(/TOKEN|KEY|SECRET|PASSWORD|CREDENTIAL/i)

    warn "env.extra.#{key}=#{ENV[key].inspect}"
  end
  warn "argv=#{ARGV.inspect}"
  warn "========== SLOVOKLAD BOOT DIAGNOSTICS END (intentional exit 78) =========="
  exit 78
end

# app.rb

APP_ROOT = begin
  File.realpath(__dir__)
rescue SystemCallError
  File.expand_path(__dir__)
end.freeze unless defined?(APP_ROOT)

# Preserve the original CLI arguments before the CLI parser can consume them.
APP_ORIGINAL_ARGV = ARGV.dup.freeze unless defined?(APP_ORIGINAL_ARGV)

require 'ratatui_ruby'
require 'fileutils'
require 'time'
require_relative 'lib/performance_diagnostics'
require 'clipboard'
require 'io/console'
require 'yaml'
require 'unicode/display_width'
require_relative 'models/library'
require_relative 'models/deck_context_generation_service'
require_relative 'models/verb_table_meaning_fill_service'
require_relative 'models/cygnet_verb_meaning_lookup'
require_relative 'models/cloudflare_ai_context_generator'
require_relative 'models/provider_credentials_store'
require_relative 'lib/library_history_manager'
require_relative 'lib/rattree'
require_relative 'config/software_cursor'
require_relative 'audio/sound_manager'
require_relative 'config/terminal_theme_resolver'

# LOAD-BEARING INITIALIZATION: Load all configuration files FIRST, including AppConfig!
# This makes AppConfig available to the Library classes immediately.
Dir[File.join(__dir__, 'config', '*.rb')].sort.each { |file| require_relative file }

Dir[File.join(__dir__, 'controllers', 'concerns', '*_mouse_handler.rb')].sort.each do |file|
  require_relative file
end

# 🚀 ACTIVATED: Only now enable the CLI handler gatekeeper.
require_relative 'config/cli_handler'
target_file = CliHandler.handle_arguments

AppConfig.settings.load

if target_file && !target_file.empty?
  target_file = "#{target_file}.json" if File.extname(target_file).empty?
  AppConfig.settings.last_opened_filename = target_file
  AppConfig.settings.save
end

begin
  Dir[File.join(__dir__, 'views', '*.rb')].sort.each do |file|
    require_relative file
  end

  search_handler_path = File.join(__dir__, 'controllers', 'search_input_handler.rb')
  require_relative search_handler_path if File.exist?(search_handler_path)

  Dir[File.join(__dir__, 'controllers', '*.rb')].sort.each do |file|
    require_relative file
  end
rescue FriBidiNative::Unavailable => e
  warn e.message
  exit 1
end

class RatatuiRubyApp
  EVENT_WAIT_TIMEOUT = 3600.0
  SPINNER_DURATION = 0.5
  VIEW_SWITCH_ANIMATION_DURATION = 0.24

  include LibraryHistoryManager
  include StartupView
  include NavigationInputHandler
  include MenuMouseHandler
  include TreeMouseHandler
  include TableMouseHandler
  include DrillMouseHandler
  include TwoOfAKindMouseHandler
  include PlayMemoryMouseHandler

  attr_reader :popup, :library_tree, :library, :software_cursor

  def initialize
    initialize_runtime_objects
    initialize_application_state
    initialize_initial_selection
    initialize_history
    @library_load_warning_pending = !@library_load_error.nil?
  end

  def initialize_runtime_objects
    @popup = PopupManager.new

    settings = AppConfig.settings
    initialize_corrupt_settings_warning(settings.load)

    load_tui_app_info

    @library = load_library
    initialize_empty_library if @library.subjects.nil? || @library.subjects.empty?
    initialize_default_verb_table_if_needed

    @tree_state = RatatuiRuby::ListState.new(0)
    @tree = RatTree.new(@library)
    @table_state = RatatuiRuby::TableState.new(0)

    # =========================================================================
    # STARTUP GUARD THROUGH DIRECT PATH RELOAD AND FALLBACK (OPTIMIZED)
    # 👉 Open the saved path directly instead of searching by name.
    # If the file is missing or has a syntax error, restore :default.
    # =========================================================================
    saved_theme = settings.respond_to?(:theme) ? settings.theme : :default
    saved_theme_sym = saved_theme.to_s.strip.downcase.to_sym
    built_in_themes = %i[default bw cga crt amber borland ttx c64 tos terminal]

    # Retrieve the saved path.
    saved_theme_path = if settings.respond_to?(:custom_theme_path)
                         settings.custom_theme_path
                       elsif settings.instance_variable_defined?(:@custom_theme_path)
                         settings.instance_variable_get(:@custom_theme_path)
                       end

    unless built_in_themes.include?(saved_theme_sym) || saved_theme_path.to_s.strip.empty?
      begin
        raise settings.language_string(:statusbar_file_removed_or_deleted) unless File.exist?(saved_theme_path.to_s)

        boot_payload = ThemeLoader.load_file(saved_theme_path.to_s)

        unless boot_payload.is_a?(Hash) && !boot_payload.empty?
          raise setting.language_string(:statusbar_theme_hash_error)
        end

        # Restore the display-label metadata.
        fallback_label = saved_theme_sym.to_s.capitalize
        theme_label = boot_payload.delete(:name) || boot_payload.delete('name') || fallback_label

        if settings.respond_to?(:custom_theme_name=)
          settings.custom_theme_name = theme_label.to_s
        else
          settings.instance_variable_set(:@custom_theme_name, theme_label.to_s)
        end

        # Inject the TrueColor hex colors directly into the caches.
        boot_payload.each do |t_key, hex_str|
          if settings.respond_to?(:set_theme_item)
            settings.set_theme_item(t_key, hex_str)
          elsif settings.respond_to?(:theme_items) && AppConfig.settings.theme_items
            settings.theme_items[t_key] = hex_str.to_s
          end
        end
      rescue Exception
        # EMERGENCY FALLBACK: If the file is corrupt, missing, or moved, restore :default unconditionally!
        if settings.respond_to?(:theme=)
          settings.theme = :default
        elsif settings.respond_to?(:set_theme)
          settings.set_theme(:default)
        end

        # Thoroughly clear the custom configuration caches.
        %i[@custom_theme_name @custom_theme_path].each do |var|
          settings.instance_variable_set(var, nil)
        end
        if settings.respond_to?(:custom_theme_name=)
          settings.custom_theme_name = nil
          settings.custom_theme_path = nil
        end
        settings.save
      end
    end
    sort_library_tree_layers!
  end

  def initialize_corrupt_settings_warning(settings_loaded)
    @corrupt_settings_warning_pending = !settings_loaded && AppConfig.settings.corrupt_on_load
  end

  def show_corrupt_settings_warning
    return unless @corrupt_settings_warning_pending

    current_lang = AppConfig.settings.language
    @popup.show(
      title: " #{AppTranslations::TRANSLATIONS[current_lang][:alert_title]} ",
      message: "#{AppTranslations::TRANSLATIONS[current_lang][:alert_config_err_msg]}.",
      type: :info
    )
    # Mark this as a regular warning so closing it restores focus to the tree.
    @popup.active_popup[:restore_focus] = :tree
    @corrupt_settings_warning_pending = false
  end

  def initialize_terminal_theme
    settings = AppConfig.settings
    return unless settings.theme.to_sym == :terminal

    resolver = TerminalThemeResolver.new
    resolver.load_colors

    resolved = resolver.resolve(
      AppThemes::THEME_DATA[:terminal],
      AppThemes::THEME_DATA[:default]
    )

    resolved = resolver.apply_terminal_contrast(resolved)

    resolved.each do |key, color|
      settings.set_theme_item(key, color)
    end

    # Keep the terminal's actual ANSI colors available to the startup contrast
    # picker, without changing the colors used by the rest of the interface.
    resolver.ansi_palette.each do |index, color|
      settings.set_theme_item("startup_palette_ansi_#{index}", color)
    end
  end

  def load_tui_app_info
    app_info_path = File.join(__dir__, 'app_info.yml')

    app_info = YAML.safe_load(
      File.read(app_info_path),
      permitted_classes: [],
      aliases: false
    ) || {}

    @app_name = app_info.fetch('app_name')
    @app_version = app_info.fetch('app_version')
    @app_copyright_year = app_info.fetch('app_copyright_year')
  end

  def load_library
    # Retrieve the last-opened workspace directly from persistent settings.
    configured_last_file = AppConfig.settings.last_opened_filename
    last_file = configured_last_file

    if last_file.nil? || last_file.to_s.strip.empty?
      fallback_name = defined?(@app_name) && @app_name ? "#{@app_name.to_s.downcase}.json" : "#{@app_name}.json"
      last_file = fallback_name
    end

    # =========================================================================
    # MATCH THE STATUS BAR HANDLER (THE DEFINITIVE FIX)
    # 👉 Instead of using the unreliable 'Library.load' class loader,
    # instantiate a clean Library and call the proven '.open' method.
    # This is the same logic that works inside the app.
    # =========================================================================
    db = Library.new
    if File.exist?(last_file)
      open_result = db.open(last_file)
      @library_load_error = { filename: last_file, error: open_result } if open_result.is_a?(StandardError)
      remembered_table_id = AppConfig.settings.last_selected_verb_table_id
      db.select_verb_table(remembered_table_id) if !open_result.is_a?(StandardError) && remembered_table_id.is_a?(String)
    elsif configured_last_file && !configured_last_file.to_s.strip.empty?
      @library_load_error = {
        filename: last_file,
        error: Errno::ENOENT.new("Library file not found: #{last_file}")
      }
    end
    db
  rescue StandardError => e
    @library_load_error = { filename: last_file, error: e }
    Library.new
  end

  def initialize_default_verb_table_if_needed
    return unless Array(@library.verb_tables).empty?
    return if @library_load_error

    filename = AppConfig.settings.last_opened_filename
    if filename.nil? || filename.to_s.strip.empty?
      filename = "#{@app_name.to_s.downcase}.json"
    end

    begin
      AppConfig.settings.last_opened_filename = filename
      AppConfig.settings.save if AppConfig.settings.respond_to?(:save)
      @library.import_verb_table_dataset('en')
      save_result = @library.save(filename)
      raise save_result if save_result.is_a?(StandardError)
    rescue StandardError => error
      warn "\e[31mError initializing default English verb table:\e[0m #{error.message}"
    end
  end

  def show_library_load_warning
    return unless @library_load_warning_pending && @library_load_error

    filename = @library_load_error[:filename]
    error = @library_load_error[:error]
    display_filename = File.basename(filename.to_s)
    current_lang = AppConfig.settings.language
    translations = AppTranslations::TRANSLATIONS[current_lang]
    if error.is_a?(Errno::ENOENT)
      warning = "#{translations[:alert_library_file_not_found]}: #{display_filename}.\n#{translations[:alert_library_missing_new]}"
    else
      warning = "#{translations[:alert_library_not_loaded]}: #{display_filename}.\n#{translations[:alert_library_file_unreadable]}."
    end

    @popup.show(
      title: " #{translations[:alert_title]} ",
      message: warning,
      type: :info
    )
    # Use the same standard alert popup and focus restoration as the settings warning.
    @popup.active_popup[:restore_focus] = :tree
    @library_load_warning_pending = false
  end

  def initialize_empty_library
    # 1. Clear any damaged subjects array.
    @library.subjects = []

    # 2. Rebuild the required minimum hierarchy unconditionally.
    new_sub = Subject.new('Subject')
    new_src = Source.new('Source')
    new_deck = Deck.new('Deck')

    new_src.decks << new_deck
    new_sub.sources << new_src
    @library.subjects << new_sub

    # Keep this safe default when the configured workspace failed to load;
    # do not silently replace it with a different file.
    return if @library_load_error

    # 3. THE RECONSTRUCTION LOCK:
    # Try to open the file defensively. If opening fails or leaves the subjects array
    # completely empty, restore the default structure immediately.
    fallback_is_file = defined?(@app_name) && @app_name ? "#{@app_name.to_s.downcase}.json" : "#{@app_name}.json"

    return unless File.exist?(fallback_is_file)

    open_result = @library.open(fallback_is_file)

    # If the opened file contains corrupt JSON (StandardError) or no data at all:
    return unless open_result.is_a?(StandardError) || @library.subjects.nil? || @library.subjects.empty?

    # Remove the empty shell and restore the default structure permanently.
    @library.subjects = [new_sub]
  end

  def initialize_application_state
    @cli_no_sounds_override = defined?(CliHandler) && CliHandler.options[:no_sounds] == true
    @test_show_context = true
    @show_table_dividers = AppConfig.settings.table_dividers_enabled
    @current_sort_col = :none
    @current_sort_dir = :asc
    @current_page = 1
    @edit_mode = false
    @search_query = ''
    @search_case_sensitive = false
    @search_regex = false
    @search_matches = []
    @search_current_match_idx = -1
    @selected_table_rows = []
    @selected_tree_paths = []

    @active_cards_cache_node = nil
    @active_cards_cache_cards = nil
    @table_visual_cache = {}
    @table_search_regex_signature = nil
    @table_search_regex_cache = nil

    @awaiting_save_confirmation = nil

    # @active_menu_keys = MenuBarView::MENU_DATA.keys # => ['App', 'File', 'Help']
    @active_menu_idx = 0
    @active_submenu_idx = 0
    @menu_dropdown_open = false
    @last_focus = :tree

    # Check whether the '--skip-startup' flag was passed through the terminal.
    if ARGV.include?('--skip-startup') || CliHandler.options[:skip_startup] == true
      @active_focus = :tree
      @last_focus   = :tree
    else
      @active_focus = :startup_screen
      @last_focus   = :startup_screen
    end

    @statusbar_field = ::RatinField.new
    @statusbar_field.placeholder = ''

    @quit_requested = false
    @command_mode_visible = false
    @library_dirty = false

    @software_cursor = SoftwareCursor.new

    @animation_tick = 0
    @spinner_countdown = 0
    @spinner_expires_at = nil
    @spinner_sound_at = nil

    @test_starting = false
    @test_start_sound = nil
    @test_start_sound_deadline = nil
  end

  def initialize_initial_selection
    first_subject = @library.subjects&.first
    first_source  = first_subject&.sources&.first
    first_deck    = first_source&.decks&.first

    # FORCE INITIAL SAFE INTEGER STATE:
    @tree_state ||= RatatuiRuby::ListState.new(0)
    @table_state ||= RatatuiRuby::TableState.new(0)

    if first_subject && first_source && first_deck && @tree
      initialize_first_tree_selection(first_subject, first_source, first_deck)
    else
      @tree_state.select(0)
      @table_state.select(0)
      @active_focus = :tree
    end

    if ARGV.include?('--skip-startup') || (defined?(CliHandler) && CliHandler.respond_to?(:options) && CliHandler.options[:skip_startup] == true)
      @active_focus = :tree
      @last_focus   = :tree
    else
      @active_focus = :startup_screen
      @last_focus = :startup_screen
    end

    return unless @tree_state.selected.nil?

    @tree_state.select(0)
  end

  def initialize_first_tree_selection(first_subject, first_source, first_deck)
    sub_path = [first_subject.id.to_s]
    src_path = sub_path + [first_source.id.to_s]
    deck_path = src_path + [first_deck.id.to_s]

    @tree.expanded_paths ||= []
    @tree.expanded_paths << sub_path unless @tree.expanded_paths.include?(sub_path)
    @tree.expanded_paths << src_path unless @tree.expanded_paths.include?(src_path)

    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
    @tree.selected_path = sub_path
    @tree_state.select(0)

    selected_node = @tree.visible_nodes&.find do |node|
      node[:path] == sub_path
    end

    @selected_tree_type = selected_node&.dig(:type)
    @current_subject_idx = 0
    @current_source_idx  = 0
    @current_deck_idx    = 0
    @active_focus = :tree
    @table_state.select(0)
  end

  def select_first_deck_row(deck_path)
    if @tree.respond_to?(:visible_nodes) && @tree.visible_nodes
      deck_row_idx = @tree.visible_nodes.index { |node| node[:path] == deck_path }
      @tree_state.select(deck_row_idx || 2)
    else
      @tree_state.select(2)
    end
  end

  def initialize_history
    return unless respond_to?(:init_history)

    init_history
    @initial_history_snapshot = build_history_entry(current_history_target) if @library
  end

  def active_cards
    nodes = @tree&.visible_nodes || []
    selected_path = @tree&.selected_path
    selected_index = nodes.index { |item| item[:path] == selected_path }
    node = nodes[selected_index || 0]

    unless node && node[:type] == :deck && node[:object]
      @active_cards_cache_node = nil
      @active_cards_cache_cards = nil
      return []
    end

    cards = node[:object].cards || []
    if @active_cards_cache_node.equal?(node[:object]) &&
       @active_cards_cache_cards.equal?(cards)
      return @active_cards_cache_cards
    end

    @active_cards_cache_node = node[:object]
    @active_cards_cache_cards = cards
  end

  def handle_two_of_a_kind_start_action
    return unless @current_study_mode == :two_of_a_kind
    return unless @two_of_a_kind_start_action_pending

    @two_of_a_kind_start_action_pending = false

    if @two_of_a_kind_waiting_for_answer
      process_two_of_a_kind_computer_question
    else
      execute_two_of_a_kind_ask_turn
    end
  end

  def terminal_check
    term_program = ENV['TERM_PROGRAM'].to_s.downcase
    term_version = ENV['TERM_PROGRAM_VERSION'].to_s

    if term_program.include?('apple_terminal')
      puts "\e[31mError:\e[0m #{@app_name} does not work in this terminal. Use a modern terminal emulator like Gostty or iTerm2."
      exit(1)
    end

    return unless term_program.include?('iterm') && term_version.empty?

    # Convert version strings safely into numerical arrays ("3.7.2" ->)
    current_version = term_version.split('.').map(&:to_i)
    minimum_required = [3, 7, 3]

    # Array comparison in Ruby evaluates element-by-element left-to-right natively
    return unless (current_version <=> minimum_required) < 0

    puts "\e[31mError:\e[0m #{@app_name} requires \e[33miTerm2 version 3.7.3\e[0m or higher."
    puts 'Reason: older versions have rendering bugs that affect pop-ups containing bidirectional (bidi) characters.'
    puts "Current detected version: #{term_version}"
    exit(1)
  end

  def run
    terminal_check

    initialize_terminal_theme

    @kitty_keyboard_enabled = false
    @mouse_capture_enabled = false
    # message = nil

    begin
      # Hide the system native cursor completely on boot
      print "\e[?25l"
      $stdout.flush

      enable_mouse_capture unless CliHandler.options[:no_mouse]

      RatatuiRuby.run do |tui|
        # Kitty keyboard protocol inschakelen op het alternate scherm.
        enable_kitty_keyboard_protocol

        # Native mouse pointer: normal arrow instead of busy pointer.
        set_native_mouse_pointer

        print "\e[8l" # app handles bidi, not the terminal.
        $stdout.flush

        # Consult iTerm2 BIDI support:
        # Terminals that don't support DECRQM won't reply at all, so use a timeout if you query it.
        # One caveat: the reply doesn't account for the Advanced setting that turns off reordering only in the alternate screen, so a TUI could see 1 even though nothing is being reordered there.

        # tty = File.open('/dev/tty', 'r+')
        # reply = +''

        # tty.raw do |io|
        #  io.write("\e[8$p")
        #  io.flush

        #  while IO.select([io], nil, nil, 1)
        #    reply << io.read(1)
        #    break if reply.end_with?('$y')
        #  end
        # end

        # message = case reply
        #          when "\e[8;1$y"
        #            'BIDI reordering is on (implicit mode, the default)'
        #          when "\e[8;2$y"
        #            'Bidi is turned off with \e[8l (explicit mode).' # this is replied when using iTerm2
        #          when "\e[8;4$y"
        #            "BIDI reordering can't be turned on; the escape sequence or RTL support is disabled."
        #          else
        #            "Unknown terminal reply: #{reply.inspect}"
        #         end

        # tty.puts message

        run_event_loop(tui)
      ensure
        # Reset native pointer before leaving the alternate screen.
        reset_native_mouse_pointer

        # Kitty keyboard protocol herstellen vóór het verlaten van het alternate scherm.
        disable_kitty_keyboard_protocol

        # puts message
      end
    ensure
      SoundManager.shutdown
      restore_terminal_state
    end

    # Restart only after RatatuiRuby and the terminal cleanup hooks have returned.
    if @restart_command
      SlovoKladRuntimeLog.write('restart_exec_start', command: @restart_command, cwd: Dir.pwd)
      begin
        if @clear_tebako_cache_before_restart
          cache_path = File.join(Dir.home, '.tebako')
          SlovoKladRuntimeLog.write('restart_tebako_cache_clear_start', path: cache_path)
          FileUtils.rm_rf(cache_path)
          raise "Tebako cache still exists after cleanup: #{cache_path}" if File.exist?(cache_path)

          SlovoKladRuntimeLog.write('restart_tebako_cache_cleared', path: cache_path)
        end
        exec(*@restart_command)
      rescue StandardError => e
        SlovoKladRuntimeLog.write('restart_exec_failed', class: e.class.name, message: e.message, backtrace: e.backtrace)
        raise
      end
    end
  end

  # CENTRAL AUTOMATIC TIMER TICK (ACTIVE):
  # This method is called on every iteration of the run_event_loop.
  # It keeps the spinner counting down smoothly.

  def handle_spinner_tick
    return unless @spinner_expires_at

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @animation_tick = (now * 16).to_i

    if @spinner_sound_at && now >= @spinner_sound_at
      SoundManager.play(:switch) if @spinner_play_sound
      @spinner_sound_at = nil
    end

    if now >= @spinner_expires_at
      @spinner_countdown = 0
      @spinner_expires_at = nil
      @spinner_sound_at = nil
    else
      @spinner_countdown = 1
    end
  end

  # Animate the view-switch glyph briefly after either keyboard or mouse activation.
  # The animation is intentionally short and uses single-cell Unicode glyphs.
  def trigger_view_switch_animation
    @view_switch_animation_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @view_switch_animation_expires_at = @view_switch_animation_started_at + VIEW_SWITCH_ANIMATION_DURATION
  end

  def active_view_switch_symbol
    target_symbol = @verb_table_view_active ? '⇆' : '⇄'
    return target_symbol unless @view_switch_animation_started_at && @view_switch_animation_expires_at

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    if now >= @view_switch_animation_expires_at
      @view_switch_animation_started_at = nil
      @view_switch_animation_expires_at = nil
      return target_symbol
    end

    source_symbol = @verb_table_view_active ? '⇄' : '⇆'
    frames = [source_symbol, '↔', target_symbol]
    elapsed = now - @view_switch_animation_started_at
    frame_index = [(elapsed / (VIEW_SWITCH_ANIMATION_DURATION / frames.length)).floor, frames.length - 1].min
    frames[frame_index]
  end

  # Central timing for every keyboard and mouse panel switch.
  def trigger_spinner(play_sound: false)
    return unless AppConfig.settings.spinner_enabled

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @spinner_expires_at = now + SPINNER_DURATION
    @spinner_sound_at = now + (SPINNER_DURATION / 2.0)
    @spinner_play_sound = play_sound
    @spinner_countdown = 1
    @animation_tick = (now * 16).to_i
  end

  # CONDITIONAL MENU BAR ROTATION INDICATOR:
  # Return the active character while the timer is running, or a blank space.
  def active_bar_spinner_symbol(force: false)
    return ' ' unless AppConfig.settings.spinner_enabled

    if !force && (!defined?(@spinner_countdown) ||
                    @spinner_countdown.to_i <= 0)
      return ' '
    end

    spin_chars = %w[⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏]

    tick = if force
             (Process.clock_gettime(Process::CLOCK_MONOTONIC) * 16).to_i
           else
             @animation_tick.to_i
           end

    spin_chars[tick % spin_chars.length]
  end

  def enable_kitty_keyboard_protocol
    return if @kitty_keyboard_enabled

    $stdout.write("\e[>1u")
    $stdout.flush
    @kitty_keyboard_enabled = true
  end

  def disable_kitty_keyboard_protocol
    return unless @kitty_keyboard_enabled

    $stdout.write("\e[<u")
    $stdout.flush
    @kitty_keyboard_enabled = false
  end

  # Native mouse pointer shape for supported terminals.
  def native_mouse_pointer_shape
    case ENV['TERM_PROGRAM'].to_s.downcase
    when /ghostty/
      'default'
    when /iterm/
      'arrow'
    end
  end

  NATIVE_MOUSE_POINTER_REFRESH_INTERVAL = 2.0

  def set_native_mouse_pointer
    return if CliHandler.options[:no_mouse]

    shape = native_mouse_pointer_shape
    return unless shape

    $stdout.write("\e]22;#{shape}\e\\")
    $stdout.flush

    @native_mouse_pointer_shape_set = true
    @native_mouse_pointer_last_set_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # Some terminal emulators or TUI operations can replace the native pointer
  # shape while the app is running. Reassert it occasionally, not on every frame.
  def refresh_native_mouse_pointer
    return unless @native_mouse_pointer_shape_set

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    last_set_at = @native_mouse_pointer_last_set_at || 0.0
    return if now - last_set_at < NATIVE_MOUSE_POINTER_REFRESH_INTERVAL

    set_native_mouse_pointer
  end

  def reset_native_mouse_pointer
    return unless @native_mouse_pointer_shape_set

    $stdout.write("\e]22;\e\\")
    $stdout.flush

    @native_mouse_pointer_shape_set = false
  end

  def enable_mouse_capture
    # supported = RatatuiRuby::Terminal.supports_keyboard_enhancement?

    # File.open('slovoklad_keyboard_support.log', 'a') do |f|
    #   f.puts "[#{Time.now}] supports_keyboard_enhancement=#{supported.inspect}"
    #   f.puts "[#{Time.now}] TERM=#{ENV['TERM']} TERM_PROGRAM=#{ENV['TERM_PROGRAM']}"
    # end

    return unless RatatuiRuby.respond_to?(:enable_mouse_capture!)

    RatatuiRuby.enable_mouse_capture!
    @mouse_capture_enabled = true
  end

  def cloudflare_credentials
    stored = ProviderCredentialsStore.new.read('cloudflare')
    {
      account_id: ENV['CLOUDFLARE_ACCOUNT_ID'].to_s.strip.empty? ? stored['account_id'] : ENV['CLOUDFLARE_ACCOUNT_ID'],
      api_token: ENV['CLOUDFLARE_API_TOKEN'].to_s.strip.empty? ? stored['api_token'] : ENV['CLOUDFLARE_API_TOKEN']
    }
  end

  def cloudflare_credentials_configured?
    credentials = cloudflare_credentials
    !credentials[:account_id].to_s.strip.empty? && !credentials[:api_token].to_s.strip.empty?
  end

  def selected_library_deck
    nodes = @tree&.visible_nodes || []
    selected_path = @tree&.selected_path
    node = nodes.find { |item| item[:path] == selected_path }

    node[:object] if node && node[:type] == :deck
  end

  def deck_context_generation_needed?(deck = selected_library_deck)
    deck && Array(deck.cards).any? { |card| card.context.to_s.strip.empty? }
  end

  def request_verb_table_meaning_fill
    table = @library&.selected_verb_table
    return false unless table
    return false if @verb_meaning_fill_pending || @verb_meaning_fill_thread&.alive?

    selected_rows = Array(@selected_table_rows).uniq.sort
    target_verbs = if selected_rows.any?
                     selected_rows.filter_map { |index| Array(table.verbs)[index] }
                   else
                     Array(table.verbs)
                   end
    return false if target_verbs.empty?

    started_in_command_mode = @active_focus == :command_mode
    origin_focus = if started_in_command_mode
                     @menu_origin_focus || @last_focus
                   else
                     @active_focus
                   end
    origin_focus = :table unless %i[tree table].include?(origin_focus)
    @menu_origin_focus = origin_focus
    @last_focus = origin_focus

    @awaiting_verb_meaning_fill = {
      table: table, verbs: target_verbs, target_language: nil, strategy: nil,
      step: :language, origin_focus: origin_focus, started_in_command_mode: started_in_command_mode
    }
    show_verb_meaning_fill_statusbar_prompt(
      AppConfig.settings.language_string(:context_generation_language_title),
      placeholder: AppConfig.settings.language_string(:context_generation_language_placeholder)
    )
  end

  # Use the existing command/status bar text field for every step of this flow.
  # RatinField renders its placeholder as subdued guidance and hides it as soon
  # as the user starts typing; it is never part of the submitted value.
  def show_verb_meaning_fill_statusbar_prompt(message, placeholder: '')
    @command_mode_visible = true
    @active_focus = :command_mode
    @statusbar_field.text = '' if defined?(@statusbar_field) && @statusbar_field
    @statusbar_field.placeholder = placeholder.to_s if defined?(@statusbar_field) && @statusbar_field
    @statusbar_field.cursor_index = 0 if @statusbar_field.respond_to?(:cursor_index=, true)
    @statusbar_field.is_focused = true if defined?(@statusbar_field) && @statusbar_field
    # Keep the prompt beside the editable field. A status message would replace
    # the command line in the bottom renderer and hide its placeholder/cursor.
    @verb_meaning_fill_prompt = message.to_s
    @status_message = nil if defined?(@status_message)
    @status_message_expires_at = nil if defined?(@status_message_expires_at)
    false
  end

  def handle_verb_meaning_fill_statusbar_input(input)
    context = @awaiting_verb_meaning_fill
    return false unless context

    settings = AppConfig.settings
    value = input.to_s.strip.downcase
    warn_and_retry = lambda do |message|
      # Show invalid input as a temporary status message. Keep the current
      # prompt context so the user can retry after the message expires.
      @statusbar_field.text = '' if defined?(@statusbar_field) && @statusbar_field
      @statusbar_field.cursor_index = 0 if @statusbar_field.respond_to?(:cursor_index=, true)
      trigger_statusbar_message(message, type: :warning, beep: settings.sounds)
      @active_focus = :command_mode
      false
    end

    case context[:step]
    when :language
      unless valid_context_generation_language_code?(value)
        return warn_and_retry.call(settings.language_string(:statusbar_context_generation_invalid_language))
      end
      context[:target_language] = value
      context[:step] = :route
      show_verb_meaning_fill_statusbar_prompt(settings.language_string(:verb_meaning_route_placeholder))
    when :route
      strategy = { '1' => 'cygnet', '2' => 'google' }[value]
      return warn_and_retry.call(settings.language_string(:verb_meaning_route_invalid)) unless strategy

      context[:strategy] = strategy
      if strategy == 'cygnet' && !CygnetVerbMeaningLookup.available?
        context[:step] = :download_consent
        show_verb_meaning_fill_statusbar_prompt(settings.language_string(:cygnet_download_placeholder))
      else
        context[:step] = :mode
        show_verb_meaning_fill_statusbar_prompt(settings.language_string(:verb_meaning_fill_mode_placeholder))
      end
    when :download_consent
      return warn_and_retry.call(settings.language_string(:cygnet_download_invalid)) unless %w[y n].include?(value)

      if value == 'n'
        return cancel_verb_meaning_fill_prompt(from_input_handler: true)
      end
      context[:step] = :mode
      show_verb_meaning_fill_statusbar_prompt(settings.language_string(:verb_meaning_fill_mode_placeholder))
    when :mode
      case value
      when '1'
        @awaiting_verb_meaning_fill = nil
        @active_focus = :table
        @last_focus = :table
        start_verb_table_meaning_fill(context[:table], target_language: context[:target_language],
                                      verbs: context[:verbs], strategy: context[:strategy], replace_existing: false)
        true
      when '2'
        if context[:strategy] == 'cygnet'
          @awaiting_verb_meaning_fill = nil
          @active_focus = :table
          @last_focus = :table
          start_verb_table_meaning_fill(context[:table], target_language: context[:target_language],
                                        verbs: context[:verbs], strategy: context[:strategy], replace_existing: true)
          true
        else
          context[:step] = :replace_confirmation
          show_verb_meaning_fill_statusbar_prompt(settings.language_string(:verb_meaning_replace_confirm))
        end
      else
        warn_and_retry.call(settings.language_string(:verb_meaning_fill_mode_invalid))
      end
    when :replace_confirmation
      return warn_and_retry.call(settings.language_string(:cygnet_download_invalid)) unless %w[y n].include?(value)

      unless value == 'y'
        context[:step] = :mode
        return show_verb_meaning_fill_statusbar_prompt(settings.language_string(:verb_meaning_fill_mode_placeholder))
      end
      @awaiting_verb_meaning_fill = nil
      @active_focus = :table
      @last_focus = :table
      start_verb_table_meaning_fill(context[:table], target_language: context[:target_language],
                                    verbs: context[:verbs], strategy: context[:strategy], replace_existing: true)
      true
    else
      @awaiting_verb_meaning_fill = nil
      false
    end
  end

  def start_verb_table_meaning_fill(table, target_language: nil, verbs: Array(table.verbs), strategy: 'google', replace_existing: false)
    target_ids = Array(verbs).map { |verb| verb.id.to_s }
    copies = Array(verbs).map do |verb|
      Verb.new(infinitive: verb.infinitive.to_s, forms: verb.forms.dup, meaning: verb.meaning.to_s,
               meanings: verb.meanings.dup, study: verb.study, id: verb.id,
               dataset_id: verb.dataset_id, source_ids: Array(verb.source_ids).dup)
    end
    snapshot = VerbTable.new(language: table.language, name: table.name, verbs: copies, id: table.id,
                             sources: Marshal.load(Marshal.dump(Array(table.sources))),
                             meaning_language: table.meaning_language, custom: table.custom,
                             form_columns: table.form_columns)
    @verb_meaning_fill_table_id = table.id
    @verb_meaning_fill_target_ids = target_ids
    @verb_meaning_fill_pending = true
    @verb_meaning_fill_mutex ||= Mutex.new
    @verb_meaning_fill_result = nil
    @verb_meaning_fill_thread = Thread.new do
      begin
        if strategy == 'cygnet' && !CygnetVerbMeaningLookup.available?
          CygnetVerbMeaningLookup.download!
        end
        stats = VerbTableMeaningFillService.new(strategy: strategy, include_sourced_data: !replace_existing).fill(snapshot, target_language: target_language, replace_existing: replace_existing)
        payload = { table: snapshot, stats: stats, strategy: strategy }
      rescue StandardError => error
        payload = { error: error }
      end
      @verb_meaning_fill_mutex.synchronize { @verb_meaning_fill_result = payload }
    end
    trigger_statusbar_message(
      AppConfig.settings.language_string(:statusbar_verb_meaning_fill_started),
      type: :info,
      expires: false
    )
    true
  end

  def handle_verb_table_meaning_fill_completion
    return unless @verb_meaning_fill_pending && @verb_meaning_fill_mutex

    result = @verb_meaning_fill_mutex.synchronize do
      value = @verb_meaning_fill_result
      @verb_meaning_fill_result = nil if value
      value
    end
    return unless result

    @verb_meaning_fill_pending = false
    @verb_meaning_fill_thread = nil
    table = @library&.find_verb_table(@verb_meaning_fill_table_id)
    @verb_meaning_fill_table_id = nil
    target_ids = Array(@verb_meaning_fill_target_ids)
    @verb_meaning_fill_target_ids = nil

    if result[:error]
      trigger_statusbar_message(
        "#{AppConfig.settings.language_string(:statusbar_verb_meaning_fill_failed)}: #{result[:error].message}",
        type: :warning
      )
      return
    end

    stats = result[:stats] || {}
    if stats[:nothing_to_do]
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_nothing_to_do), type: :info)
      return
    end
    if stats[:language_undetermined]
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_verb_meaning_language_undetermined), type: :warning)
      return
    end

    if table
      updates = result[:table]
      if stats[:filled].to_i.positive?
        allow_snapshot!
        save_history_snapshot
      end
      live_by_id = Array(table.verbs).select { |verb| target_ids.include?(verb.id.to_s) }
                                       .to_h { |verb| [verb.id.to_s, verb] }
      Array(updates.verbs).each do |updated|
        live = live_by_id[updated.id.to_s]
        next unless live
        updated.meanings.each do |code, meaning|
          live.set_meaning(code, meaning) if (stats[:replace_existing] || live.meaning_for(code).to_s.strip.empty?) && !meaning.to_s.strip.empty?
        end
        live.source_ids = (Array(live.source_ids) + Array(updated.source_ids)).uniq
      end
      table.sources = (Array(table.sources) + Array(updates.sources)).uniq { |source| source['id'] }
      table.meaning_language = updates.meaning_language
      if stats[:filled].to_i.positive?
        @library_dirty = true
        @table_visual_cache = {}
      end
    end

    message_key = result[:strategy] == 'cygnet' ?
      :statusbar_verb_meaning_fill_completed_cygnet :
      :statusbar_verb_meaning_fill_completed_google
    message = AppConfig.settings.language_string(message_key)
      .gsub('%{filled}', stats[:filled].to_i.to_s)
      .gsub('%{failed}', stats[:failed].to_i.to_s)
    trigger_statusbar_message(message, type: :info)
  end

  def request_deck_context_generation
    deck = selected_library_deck
    return false unless deck
    return false if @context_generation_thread&.alive? || @context_generation_pending

    selected_rows = Array(@selected_table_rows).uniq.sort
    target_cards = if selected_rows.any?
                     selected_rows.filter_map { |index| Array(deck.cards)[index] }
                   else
                     Array(deck.cards)
                   end
    return false if target_cards.empty?

    @context_generation_target_card_ids = target_cards.map { |card| card.id.to_s }
    @context_generation_target_decks = nil
    @context_generation_target_paths = nil
    @context_generation_return_focus = nil

    language_placeholder = AppConfig.settings.language_string(:context_generation_language_placeholder)
    field = RatinField.new(placeholder: language_placeholder)
    @popup.show(
      title: AppConfig.settings.language_string(:context_generation_language_title),
      type: :form,
      fields: { language: field }
    ) do |data|
      language = popup_field_text(data[:language]).strip.downcase
      unless valid_context_generation_language_code?(language)
        trigger_statusbar_message(
          AppConfig.settings.language_string(:statusbar_context_generation_invalid_language),
          type: :warning
        )
        next false
      end

      @context_generation_language = language
      @active_focus = :table
      @last_focus = :table
      selected_ids = Array(@context_generation_target_card_ids)
      cards = Array(deck.cards).select { |card| selected_ids.include?(card.id.to_s) }
      if cloudflare_credentials_configured? || cards.none? { |card| card.context.to_s.strip.empty? }
        start_deck_context_generation(deck, language: language, cards: cards)
      else
        show_cloudflare_credentials_popup
      end
      true
    end
    @active_focus = :popup
    @popup.active_popup[:form_focus] = :language
    true
  end

  # Resolve the current tree selection to unique decks. Selecting a container
  # includes all of its descendants, even when the branch is collapsed.
  def request_tree_context_generation
    return false if @context_generation_thread&.alive? || @context_generation_pending

    selected_paths = Array(@selected_tree_paths).dup
    selected_paths = [@context_menu_node[:path]] if selected_paths.empty? && @context_menu_node
    selected_paths = [@tree.selected_path] if selected_paths.empty? && @tree&.selected_path
    nodes = Array(@tree&.all_nodes)
    selected_nodes = selected_paths.filter_map { |path| nodes.find { |node| node[:path] == path } }
    decks = selected_nodes.flat_map do |node|
      case node[:type]
      when :deck then [node[:object]]
      when :source then Array(node[:object]&.decks)
      when :subject then Array(node[:object]&.sources).flat_map { |source| Array(source.decks) }
      else []
      end
    end.uniq(&:object_id)

    if decks.empty?
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_nothing_to_do), type: :info)
      return false
    end
    unless decks.any? { |deck| deck_context_generation_needed?(deck) }
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_nothing_to_do), type: :info)
      return false
    end

    @context_generation_target_decks = decks
    @context_generation_target_paths = selected_paths
    @context_generation_return_focus = :tree
    language_placeholder = AppConfig.settings.language_string(:context_generation_language_placeholder)
    field = RatinField.new(placeholder: language_placeholder)
    @popup.show(
      title: AppConfig.settings.language_string(:context_generation_language_title),
      type: :form,
      fields: { language: field }
    ) do |data|
      language = popup_field_text(data[:language]).strip.downcase
      unless valid_context_generation_language_code?(language)
        trigger_statusbar_message(
          AppConfig.settings.language_string(:statusbar_context_generation_invalid_language),
          type: :warning
        )
        next false
      end

      @context_generation_language = language
      @active_focus = :tree
      @last_focus = :tree
      if cloudflare_credentials_configured?
        start_tree_context_generation(@context_generation_target_decks, language: language)
      else
        show_cloudflare_credentials_popup
      end
      true
    end
    @active_focus = :popup
    @popup.active_popup[:form_focus] = :language
    true
  end

  def start_tree_context_generation(decks, language:)
    targets = Array(decks).uniq(&:object_id).select { |deck| deck_context_generation_needed?(deck) }
    if targets.empty?
      @context_generation_target_decks = nil
      @context_generation_target_paths = nil
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_nothing_to_do), type: :info)
      return false
    end
    if @context_generation_thread&.alive? || @context_generation_pending
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_context_generation_running), type: :info)
      return false
    end

    cards_by_deck = {}
    deck_snapshots = targets.map do |deck|
      cards = Array(deck.cards).map do |card|
        copy = Card.new(card.term.to_s, card.context.to_s, card.meaning.to_s)
        copy.id = card.id
        copy
      end
      cards_by_deck[deck.id.to_s] = cards
      Struct.new(:id, :cards).new(deck.id, cards)
    end
    source_snapshot = Struct.new(:decks).new(deck_snapshots)
    subject_snapshot = Struct.new(:sources).new([source_snapshot])
    library_snapshot = Struct.new(:subjects).new([subject_snapshot])

    @context_generation_deck_ids = targets.map { |deck| deck.id.to_s }
    @context_generation_target_paths ||= targets.map { |deck| deck_tree_path(deck) }
    @context_generation_target_decks = nil
    @context_generation_pending = true
    @context_generation_mutex ||= Mutex.new
    @context_generation_result = nil
    @context_generation_thread = Thread.new do
      begin
        credentials = cloudflare_credentials
        generator = CloudflareAiContextGenerator.new(**credentials)
        stats = DeckContextGenerationService.new(context_generator: generator)
                                       .generate_library(library_snapshot, target_language: language)
        contexts = cards_by_deck.each_with_object({}) do |(deck_id, cards), result|
          result[deck_id] = cards.each_with_object({}) do |card, deck_result|
            value = card.context.to_s.strip
            deck_result[card.id.to_s] = value unless value.empty?
          end
        end
        payload = { contexts_by_deck: contexts, stats: stats }
      rescue StandardError => error
        payload = { error: error }
      end
      @context_generation_mutex.synchronize { @context_generation_result = payload }
    end

    trigger_statusbar_message(
      AppConfig.settings.language_string(:statusbar_context_generation_started),
      type: :info,
      expires: false
    )
    true
  end

  def apply_tree_context_generation_result(result)
    deck_ids = Array(@context_generation_deck_ids)
    target_paths = Array(@context_generation_target_paths)
    @context_generation_deck_ids = nil
    @context_generation_target_paths = nil

    if result[:error]
      trigger_statusbar_message(
        "#{AppConfig.settings.language_string(:statusbar_context_generation_failed)}: #{result[:error].message}",
        type: :warning
      )
      return
    end

    contexts_by_deck = result[:contexts_by_deck] || {}
    updates = []
    deck_ids.each do |deck_id|
      deck = find_library_deck_by_id(deck_id)
      next unless deck

      card_contexts = contexts_by_deck[deck_id] || {}
      Array(deck.cards).each do |card|
        context = card_contexts[card.id.to_s]
        updates << [card, context] if card.context.to_s.strip.empty? && context && !context.empty?
      end
    end

    if updates.any?
      allow_snapshot!
      save_history_snapshot(target: { type: :tree, path: target_paths.first || [] })
      updates.each { |card, context| card.context = context }
      @library_dirty = true
      @active_cards_cache_node = nil
      @active_cards_cache_cards = nil
      @table_visual_cache = {}
    end

    stats = result[:stats] || {}
    if updates.empty? && stats[:contexts_already_present].to_i.positive? &&
       stats[:generation_failed].to_i.zero? && stats[:language_undetermined].to_i.zero?
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_nothing_to_do), type: :info)
      return
    end

    message = AppConfig.settings.language_string(:statusbar_context_generation_completed)
      .gsub('%{generated}', updates.length.to_s)
      .gsub('%{failed}', stats[:generation_failed].to_i.to_s)
      .gsub('%{language_undetermined}', stats[:language_undetermined].to_i.to_s)
    trigger_statusbar_message(message, type: :info)
  end

  def valid_context_generation_language_code?(language)
    supported_codes = %w[
      aa ab ae af ak am an ar as av ay az ba be bg bh bi bm bn bo br bs ca ce ch co
      cr cs cu cv cy da de dv dz ee el en eo es et eu fa ff fi fj fo fr fy ga gd gl
      gn gu gv ha he hi ho hr ht hu hy ia id ie ig ik io is it iu ja jv ka kg ki kk
      kl km kn ko kr ks ku kv kw ky la lb lg li ln lo lt lu lv mg mh mi mk ml mn mr ms
      mt my na nb nd ne ng nl nn no nr nv ny oc oj om or os pa pi pl ps pt qu rm rn
      ro ru rw sa sc sd se sg si sk sl sm sn so sq sr ss st su sv sw ta te tg th ti
      tk tl tn to tr ts tt tw ty ug uk ur uz ve vi vo wa wo xh yi yo za zh zu
    ]
    supported_codes.include?(language.to_s.downcase)
  end

  def show_cloudflare_credentials_popup(generate_after_save: true)
    unless generate_after_save
      return_focus = [@menu_origin_focus, @cockpit_panel_anchor, @last_focus].find do |focus|
        %i[tree table].include?(focus)
      end || :tree
      @last_focus = return_focus
    else
      @last_focus = :table
    end
    # Pre-fill credentials already stored for this workspace so the user can
    # keep them unchanged or edit either value.
    saved_credentials = ProviderCredentialsStore.new.read('cloudflare')
    fields = {
      account_id: RatinField.new(placeholder: 'Account ID'),
      api_token: RatinField.new(placeholder: 'API token')
    }
    fields[:account_id].text = saved_credentials['account_id'].to_s
    fields[:api_token].text = saved_credentials['api_token'].to_s
    fields[:api_token].secret = true
    @popup.show(title: 'Credentials', type: :form, fields: fields) do |data|
      account_id = data[:account_id].to_s.strip
      api_token = data[:api_token].to_s.strip
      if account_id.empty? || api_token.empty?
        trigger_statusbar_message('Both Cloudflare Account ID and API token are required.', type: :warning)
        next false
      end

      begin
        CloudflareAiContextGenerator.new(account_id: account_id, api_token: api_token).validate_credentials!
      rescue StandardError => error
        trigger_statusbar_message("Cloudflare credentials not accepted: #{error.message}", type: :warning)
        next false
      end

      begin
        ProviderCredentialsStore.new.write('cloudflare', account_id: account_id, api_token: api_token)
      rescue StandardError => error
        trigger_statusbar_message("Could not save Cloudflare credentials: #{error.message}", type: :warning)
        next false
      end
      @active_focus = generate_after_save ? (@context_generation_return_focus || :table) : @last_focus
      @last_focus = @active_focus
      if generate_after_save
        if Array(@context_generation_target_decks).any?
          start_tree_context_generation(@context_generation_target_decks, language: @context_generation_language)
        else
          target_ids = Array(@context_generation_target_card_ids)
          deck = selected_library_deck
          cards = Array(deck&.cards).select { |card| target_ids.include?(card.id.to_s) }
          start_deck_context_generation(deck, language: @context_generation_language, cards: cards)
        end
        @context_generation_return_focus = nil
      else
        trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_cloudflare_credentials_saved), type: :info)
      end
      true
    end
    @popup.active_popup[:field_labels] = {
      account_id: '♙',
      api_token: '❖'
    }
    @popup.active_popup[:form_heading] = 'Cloudflare'
    @active_focus = :popup
    @popup.active_popup[:form_focus] = :account_id
    true
  end

  def start_deck_context_generation(deck = selected_library_deck, language: @context_generation_language, cards: nil)
    return false unless deck
    cards = Array(cards || deck.cards)
    @context_generation_target_card_ids = cards.map { |card| card.id.to_s }
    unless cards.any? { |card| card.context.to_s.strip.empty? }
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_nothing_to_do), type: :info)
      return false
    end
    if @context_generation_thread&.alive? || @context_generation_pending
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_context_generation_running), type: :info)
      return false
    end

    cards_snapshot = cards.map do |card|
      copy = Card.new(card.term.to_s, card.context.to_s, card.meaning.to_s)
      copy.id = card.id
      copy
    end
    deck_snapshot = Struct.new(:id, :cards).new(deck.id, cards_snapshot)
    source_snapshot = Struct.new(:decks).new([deck_snapshot])
    subject_snapshot = Struct.new(:sources).new([source_snapshot])
    library_snapshot = Struct.new(:subjects).new([subject_snapshot])

    @context_generation_deck_id = deck.id
    @context_generation_target_card_ids = cards_snapshot.map { |card| card.id.to_s }
    @context_generation_target_path = deck_tree_path(deck)
    @context_generation_pending = true
    @context_generation_mutex ||= Mutex.new
    @context_generation_result = nil
    @context_generation_thread = Thread.new do
      begin
        credentials = cloudflare_credentials
        generator = CloudflareAiContextGenerator.new(**credentials)
        stats = DeckContextGenerationService.new(context_generator: generator).generate_library(library_snapshot, target_language: language)
        contexts = cards_snapshot.each_with_object({}) do |card, result|
          value = card.context.to_s.strip
          result[card.id.to_s] = value unless value.empty?
        end
        payload = { contexts: contexts, stats: stats }
      rescue StandardError => error
        payload = { error: error }
      end
      @context_generation_mutex.synchronize { @context_generation_result = payload }
    end

    trigger_statusbar_message(
      AppConfig.settings.language_string(:statusbar_context_generation_started),
      type: :info,
      expires: false
    )
    true
  end

  # Called by the UI event loop. The worker never mutates live cards or UI state.
  def handle_deck_context_generation_completion
    return unless @context_generation_pending && @context_generation_mutex

    result = @context_generation_mutex.synchronize do
      value = @context_generation_result
      @context_generation_result = nil if value
      value
    end
    return unless result

    @context_generation_pending = false
    @context_generation_thread = nil
    if Array(@context_generation_deck_ids).any?
      apply_tree_context_generation_result(result)
      return
    end
    deck = find_library_deck_by_id(@context_generation_deck_id)
    @context_generation_deck_id = nil
    target_card_ids = Array(@context_generation_target_card_ids)
    @context_generation_target_card_ids = nil
    @context_generation_target_path = nil

    if result[:error]
      trigger_statusbar_message(
        "#{AppConfig.settings.language_string(:statusbar_context_generation_failed)}: #{result[:error].message}",
        type: :warning
      )
      return
    end

    stats = result[:stats] || {}
    if deck && Array(deck.cards).none? { |card| card.context.to_s.strip.empty? }
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_nothing_to_do), type: :info)
      return
    end

    applied = 0
    if deck
      contexts = result[:contexts] || {}
      updates = Array(deck.cards).select { |card| target_card_ids.include?(card.id.to_s) }.filter_map do |card|
        context = contexts[card.id.to_s]
        [card, context] if card.context.to_s.strip.empty? && context && !context.empty?
      end
      if updates.any?
        allow_snapshot!
        save_history_snapshot(target: { type: :tree, path: @context_generation_target_path })
        updates.each do |card, context|
          card.context = context
          applied += 1
        end
        @library_dirty = true
        @active_cards_cache_node = nil
        @active_cards_cache_cards = nil
        @table_visual_cache = {}
      end
    end

    message = AppConfig.settings.language_string(:statusbar_context_generation_completed)
      .gsub('%{generated}', applied.to_s)
      .gsub('%{failed}', result.dig(:stats, :generation_failed).to_i.to_s)
      .gsub('%{language_undetermined}', result.dig(:stats, :language_undetermined).to_i.to_s)
    trigger_statusbar_message(message, type: :info)
  end

  def find_library_deck_by_id(deck_id)
    Array(@library&.subjects).each do |subject|
      Array(subject.sources).each do |source|
        deck = Array(source.decks).find { |item| item.id.to_s == deck_id.to_s }
        return deck if deck
      end
    end
    nil
  end

  def deck_tree_path(deck)
    Array(@library&.subjects).each do |subject|
      Array(subject.sources).each do |source|
        next unless Array(source.decks).any? { |item| item.id.to_s == deck.id.to_s }

        return [subject.id.to_s, source.id.to_s, deck.id.to_s]
      end
    end
    []
  end

  def run_event_loop(tui)
    loop do
      # Wait until the startup screen has been dismissed before checking for updates.
      # This ensures the notification can be shown in the main interface.
      start_update_check unless @active_focus == :startup_screen
      process_update_check_result
      process_manual_update_check_result
      process_update_execution_result
      # A menu action can request quit without going through the key-event
      # return path. Honour that request before rendering or polling again.
      if quit_requested?
        AppConfig.settings.save
        break
      end

      if @active_focus != :startup_screen && !@popup.active?
        if @corrupt_settings_warning_pending
          show_corrupt_settings_warning
        elsif @library_load_warning_pending
          show_library_load_warning
        end
      end

      refresh_native_mouse_pointer
      handle_test_start_transition
      handle_spinner_tick
      handle_deck_context_generation_completion
      handle_verb_table_meaning_fill_completion
      handle_test_timer_tick
      handle_two_of_a_kind_pending_turn
      check_tree_long_press
      check_tree_mouse_drag_autoscroll
      check_table_mouse_drag_autoscroll

      # TRIGGER LIVE RE-RENDER TICK WHENEVER THE CURSOR TOGGLES STATE:
      # If the clock interval elapsed, it flips the visibility register and triggers
      # a clean interface update on the fly!
      if @software_cursor.update
        # Force a frame repaint event to loop the blink fluidly
        # (This is handled by your render cycle directly below)
      end

      # LIVE TIMER TICK:
      # Force a live refresh while the spinner is active so it animates smoothly.
      if defined?(@spinner_countdown) && @spinner_countdown.to_i > 0
        # Keep the event loop running so it can advance the frames.
      end

      render_application(tui)

      handle_two_of_a_kind_start_action

      event = poll_application_event(tui)

      if event
        break if process_application_event(event)
        next if @popup.active?
      end

      # Verwerk een verlopen Quiz-antwoord pas nadat eventuele invoer is afgehandeld.
      handle_quiz_pending_card_advance
    end
  end

  def render_application(tui)
    @terminal_image_request = nil
    tui.draw do |frame|
      render_application_frame(tui, frame)
    end

    if @terminal_image_request
      @terminal_image_renderer&.display_terminal_image(@terminal_image_request)
    else
      @terminal_image_renderer&.clear_terminal_image
    end
  end

  def update_tree_visible_height(region)
    tree_region = region
    tree_inner_region = tree_region.inner(1)

    @tree_visible_height = [
      tree_inner_region.height.to_i,
      1
    ].max
  end

  def render_application_frame(tui, frame)
    frame.render_widget(RatatuiRuby::Widgets::Clear.new, frame.area)

    if @active_focus == :startup_screen
      render_startup_screen_view(tui, frame, frame.area)
      PopupView.draw(frame, @popup.active_popup, tui, os_keyboard_layout) if @popup.active? && !@popup.active_popup.nil?
      return
    end

    top_region, middle_region, bottom_region = tui.layout_split(
      frame.area,
      direction: :vertical,
      constraints: [
        tui.constraint(:length, 3),
        tui.constraint(:min, 1),
        tui.constraint(:length, 3)
      ]
    )

    draw_main_interface(tui, frame)
    update_tree_visible_height(middle_region)

    @bottom_mouse_region = {
      x: bottom_region.x,
      y: bottom_region.y,
      width: bottom_region.width,
      height: bottom_region.height
    }

    draw_bottom_region(tui, frame, bottom_region)

    if defined?(@current_study_mode) && @current_study_mode
      render_study_mode(tui, frame)
    else
      render_normal_mode(tui, frame, top_region, middle_region)
    end

    PopupView.draw(frame, @popup.active_popup, tui, os_keyboard_layout) if @popup.active? && !@popup.active_popup.nil?
  end

  def render_study_mode(tui, frame)
    settings = AppConfig.settings
    # Reserveer ruimte voor de bestaande onderste applicatieregio.
    study_canvas_height = [frame.area.height - 3, 0].max

    study_canvas_region = RatatuiRuby::Layout::Rect.new(
      0, 0, frame.area.width, study_canvas_height
    )
    @study_session_width = study_canvas_region.width

    study_title = study_mode_title.to_s

    # The study views draw a T-junction at the top border where their
    # columns meet. Keep the title and right-side controls on their own sides.
    full_table_width = [study_canvas_region.width - 1, 1].max
    available_table_width = full_table_width - 3
    left_column_width = (available_table_width / 2).floor
    titlebar_divider_x = if [:memory, :spot_the_differences].include?(@current_study_mode)
                           study_canvas_region.x + (study_canvas_region.width / 2)
                         elsif @current_study_mode == :verb_table_drill
                           table = @library&.selected_verb_table
                           columns = verb_table_drill_columns(table)
                           drill_region_width = [study_canvas_region.width - 2, 0].max
                           first_column_width = if columns.length > 1
                                                  verb_table_drill_column_widths(
                                                    drill_region_width, columns.length
                                                  ).first
                                                end
                           first_column_width ?
                             study_canvas_region.x + 2 + first_column_width :
                             study_canvas_region.x + 1 + left_column_width
                         else
                           study_canvas_region.x + 1 + left_column_width
                         end

    max_title_width = if @current_study_mode == :verb_table_drill
                         [study_canvas_region.width - 6, 0].max
                       else
                         [titlebar_divider_x - study_canvas_region.x - 4, 0].max
                       end
    title_clusters = study_title.each_char.to_a
    visible_title = +''
    title_clusters.each do |character|
      break if Unicode::DisplayWidth.of(visible_title + character) > max_title_width

      visible_title << character
    end
    if visible_title != study_title && max_title_width.positive?
      visible_title = +''
      title_clusters.each do |character|
        break if Unicode::DisplayWidth.of(visible_title + character + '…') > max_title_width

        visible_title << character
      end
      visible_title << '…'
    end
    study_title = visible_title
    @verb_table_drill_title_end_x = if @current_study_mode == :verb_table_drill
                                      study_canvas_region.x + 2 +
                                        Unicode::DisplayWidth.of(study_title) + 1
                                    end

    is_popup_active = defined?(@popup) && @popup &&
                      @popup.respond_to?(:active?) && @popup.active? &&
                      @popup.active_popup&.dig(:context_menu_source) != :study_session

    title_style = {
      fg: AppConfig.settings.theme_item(:window_title),
      bg: AppConfig.settings.theme_item(:background)
    }

    border_style = {
      fg: AppConfig.settings.theme_item(:window_border),
      bg: AppConfig.settings.theme_item(:background)
    }

    if is_popup_active
      title_style[:modifiers] = [:dim]
      border_style[:modifiers] = [:dim]
    end

    study_block = tui.block(
      title: " #{study_title} ",
      title_alignment: :left,
      title_style: title_style,
      border_style: border_style,
      style: { bg: AppConfig.settings.theme_item(:background) },
      borders: [:all],
      border_type: AppConfig.settings.corner
    )

    # Geen negatieve of onbruikbare Rect tekenen.
    return if frame.area.width <= 0 || study_canvas_height <= 0

    study_inner_region = study_block.inner(study_canvas_region) if
      study_block.respond_to?(:inner)

    study_inner_region ||= study_canvas_region

    frame.render_widget(study_block, study_canvas_region)

    # Study-session instruction and close control share the top border.
    close_label = '× '
    if %i[pair not_pair].include?(@memory_title_instruction) &&
       @memory_title_instruction_expires_at &&
       Process.clock_gettime(Process::CLOCK_MONOTONIC) >= @memory_title_instruction_expires_at
      @memory_title_instruction = :turn_card
      @memory_title_instruction_expires_at = nil
    end
    instruction = case @current_study_mode
                  when :drill, :verb_table_drill
                    settings.language_string(:study_drill_title_instruction)
                  when :spot_the_differences
                    if @test_awaiting_difficulty == true || @test_starting == true
                      ''
                    else
                      choice_key = if @spot_differences_answer_result == :right
                                     :study_spot_differences_right
                                   elsif @spot_differences_answer_result == :wrong
                                     :study_spot_differences_wrong
                                   elsif Array(@spot_differences_selected).any?
                                     :study_spot_differences_second_choice
                                   else
                                     :study_spot_differences_first_choice
                                   end
                      settings.language_string(choice_key)
                    end
                  when :quiz
                    if @quiz_has_started
                      quiz_instruction_key = @test_show_meaning ? :study_quiz_title_answer : :study_quiz_title_instruction
                      settings.language_string(quiz_instruction_key)
                    else
                      ''
                    end
                  when :multiple_choice
                    if @quiz_has_started
                      if @test_mc_answered == true
                        settings.language_string(:study_quiz_title_answer)
                      else
                        settings.language_string(:study_multiple_choice_title_instruction)
                      end
                    else
                      ''
                    end
                  when :memory
                    memory_instruction_key = {
                      turn_card: :study_memory_title_turn_card,
                      turn_next: :study_memory_title_turn_next,
                      pair: :study_memory_title_pair,
                      not_pair: :study_memory_title_not_pair
                    }.fetch(@memory_title_instruction, :study_memory_title_turn_card)
                    settings.language_string(memory_instruction_key)
                  when :two_of_a_kind
                    two_of_a_kind_title_instruction if respond_to?(:two_of_a_kind_title_instruction, true)
                  else
                    ''
                  end
    # Houd de T-kruising vrij: de rechtertekst begint pas rechts van de
    # kolomscheiding. Bij weinig ruimte verdwijnt de instructie als eerste.
    # End screens use the full title bar for the result view: do not
    # render instructions or the close control on its right-hand side.
    end_screen_visible = @test_finished_waiting == true ||
                         @test_time_was_up_notified == true ||
                         @two_of_a_kind_game_over == true
    instruction = instruction.to_s
    instruction = '' if end_screen_visible
    titlebar_right_x = titlebar_divider_x + 1
    titlebar_right_width = [
      study_canvas_region.x + study_canvas_region.width - titlebar_right_x - 1,
      0
    ].max
    required_instruction_width =
      Unicode::DisplayWidth.of(instruction) + Unicode::DisplayWidth.of(close_label) + 4
    instruction = '' if titlebar_right_width < required_instruction_width
    titlebar_spans = if instruction.empty?
                        [
                          RatatuiRuby::Text::Span.new(
                            content: " #{close_label}",
                            style: border_style
                          )
                        ]
                      else
                        [
                          RatatuiRuby::Text::Span.new(
                            content: " #{instruction} | ",
                            style: title_style
                          ),
                          RatatuiRuby::Text::Span.new(
                            content: close_label,
                            style: border_style
                          )
                        ]
                      end
    titlebar_line = RatatuiRuby::Text::Line.new(spans: titlebar_spans)
    unless titlebar_spans.empty?
      frame.render_widget(
        tui.paragraph(
          text: titlebar_line,
          alignment: :right,
          wrap: false
        ),
        RatatuiRuby::Layout::Rect.new(
          titlebar_right_x,
          study_canvas_region.y,
          titlebar_right_width,
          1
        )
      )
    end

    # Minimale ruimte voor header, tabel en context.
    minimum_width = 20
    minimum_height = 8

    if study_inner_region.width < minimum_width ||
       study_inner_region.height < minimum_height

      message_lines = [
        'Window too small',
        '',
        'Enlarge terminal',
        'to continue.'
      ]

      if study_inner_region.width > 0 && study_inner_region.height > 0
        start_y = study_inner_region.y +
                  [(study_inner_region.height - message_lines.length) / 2, 0].max

        message_lines.each_with_index do |line, index|
          y = start_y + index

          break if y >= study_inner_region.y + study_inner_region.height

          frame.render_widget(
            tui.paragraph(text: line, alignment: :center, wrap: false,
                          style: tui.style(fg: settings.theme_item(:foreground),
                                           modifiers: [2, 3].include?(index) ? [:dim] : [])),
            RatatuiRuby::Layout::Rect.new(
              study_inner_region.x,
              y,
              study_inner_region.width,
              1
            )
          )
        end
      end

      return
    end

    render_study_content(tui, frame, study_inner_region)

    # The verb-table drill draws its own top border after the study frame.
    # Redraw the right-side instruction last so it remains on that border.
    if @current_study_mode == :verb_table_drill && titlebar_right_width.positive?
      frame.render_widget(
        tui.paragraph(text: titlebar_line, alignment: :right, wrap: false),
        RatatuiRuby::Layout::Rect.new(
          titlebar_right_x,
          study_canvas_region.y,
          titlebar_right_width,
          1
        )
      )
    end
  end

  def frame_width_for_study_close_hitbox
    # Leave the final two terminal columns for the right border and padding.
    [@study_session_width.to_i - 3, 0].max
  end

  def study_mode_title
    settings = AppConfig.settings
    case @current_study_mode
    when :drill then settings.language_string(:study_drill_title)
    when :verb_table_drill then settings.language_string(:study_verb_drill_title)
    when :spot_the_differences then settings.language_string(:study_spot_differences_title)
    when :quiz then settings.language_string(:study_quiz_title)
    when :multiple_choice then settings.language_string(:study_multiple_choice_title)
    when :memory then settings.language_string(:study_play_memory_title)
    when :two_of_a_kind then settings.language_string(:study_play_two_of_a_kind_title)
    end
  end

  def render_study_content(tui, frame, region)
    settings = AppConfig.settings
    if @test_starting
      render_test_status_screen(
        tui,
        frame,
        region,
        @test_start_countdown.to_s,
        [
          case @current_study_mode
          when :quiz
            settings.language_string(:study_status_screen_quiz)
          when :spot_the_differences
            settings.language_string(:study_status_screen_spot_differences)
          else
            settings.language_string(:study_status_screen_multiple_choice)
          end,
          "#{settings.language_string(:statusbar_test_about_to_begin)}…",
          "#{settings.language_string(:statusbar_good_luck)}!"
        ]
      )

      return
    end

    case @current_study_mode
    when :drill
      render_drill_view(tui, frame, region) if respond_to?(:render_drill_view, true)
    when :verb_table_drill
      render_verb_table_drill_view(tui, frame, region) if respond_to?(:render_verb_table_drill_view, true)
    when :spot_the_differences
      render_spot_the_differences_view(tui, frame, region) if respond_to?(:render_spot_the_differences_view, true)
    when :quiz
      render_quiz_view(tui, frame, region) if respond_to?(:render_quiz_view, true)
    when :multiple_choice
      render_multiple_choice_view(tui, frame, region) if respond_to?(:render_multiple_choice_view, true)
    when :memory
      render_memory_view(tui, frame, region) if respond_to?(:render_memory_view, true)
    when :two_of_a_kind
      render_two_of_a_kind_view(tui, frame, region) if respond_to?(:render_two_of_a_kind_view, true)
    end
  end

  def render_normal_mode(tui, frame, top_region, middle_region)
    settings = AppConfig.settings
    minimum_width = 20
    minimum_height = 8

    if frame.area.width < minimum_width ||
       middle_region.height < minimum_height

      message_lines = [
        'Window too small',
        '',
        'Enlarge terminal',
        'to continue.'
      ]

      if frame.area.width > 0 && frame.area.height > 0
        start_y = [(frame.area.height - message_lines.length) / 2, 0].max

        message_lines.each_with_index do |line, index|
          y = start_y + index
          break if y >= frame.area.height

          frame.render_widget(
            tui.paragraph(text: line, alignment: :center, wrap: false,
                          style: tui.style(fg: settings.theme_item(:foreground),
                                           modifiers: [2, 3].include?(index) ? [:dim] : [])),
            RatatuiRuby::Layout::Rect.new(
              0, y, frame.area.width, 1
            )
          )
        end
      end

      return
    end

    if @verb_table_view_active
      # The verb table occupies the full middle region; the Tree is hidden.
      # Clear its previous hitbox so it cannot intercept clicks on the table.
      @tree_mouse_region = nil
      draw_top_region(tui, frame, top_region)
      draw_middle_right_region(tui, frame, middle_region)
      return
    end

    middle_left_region, _middle_buffer_region, middle_right_region = tui.layout_split(
      middle_region,
      direction: :horizontal,
      constraints: [
        tui.constraint(:percentage, 25),
        tui.constraint(:length, 1),
        tui.constraint(:percentage, 75)
      ]
    )

    draw_top_region(tui, frame, top_region)
    draw_middle_left_region(tui, frame, middle_left_region)
    draw_middle_right_region(tui, frame, middle_right_region)

    drag_count_text = nil
    drag_cursor_x = nil
    drag_cursor_y = nil

    if @table_move_dragging &&
       @table_move_drag_x &&
       @table_move_drag_y

      selected_rows = Array(@selected_table_rows)
      count = selected_rows.length

      if count == 1
        card = active_cards_for_table[selected_rows.first]
        drag_count_text = card&.term.to_s
      else
        drag_count_text = "#{count} #{settings.language_string(:drag_and_drop_cards)}"
      end

      drag_cursor_x = @table_move_drag_x.to_i + 1
      drag_cursor_y = @table_move_drag_y.to_i

    elsif @tree_move_dragging &&
          @tree_move_drag_x &&
          @tree_move_drag_y

      moving_paths = Array(@selected_tree_paths).dup
      moving_paths = [@tree.selected_path] if moving_paths.empty? && @tree&.selected_path

      moving_nodes = moving_paths.filter_map do |path|
        @tree.visible_nodes.find { |node| node[:path] == path }
      end

      count = moving_nodes.length
      types = moving_nodes.map { |node| node[:type] }.uniq

      valid_tree_drag =
        count.positive? &&
        [[:deck], [:source]].include?(types)

      if valid_tree_drag
        label =
          if types == [:deck]
            settings.language_string(:drag_and_drop_decks)
          else
            settings.language_string(:drag_and_drop_sources)
          end

        drag_count_text =
          count == 1 ? moving_nodes.first[:name].to_s : "#{count} #{label}"

        drag_cursor_x = @tree_move_drag_x.to_i + 1
        drag_cursor_y = @tree_move_drag_y.to_i
      else
        drag_count_text = nil
      end
    end

    return unless drag_count_text && !drag_count_text.empty?

    cursor_x = [
      drag_cursor_x,
      frame.area.x + frame.area.width - drag_count_text.length
    ].min

    if cursor_x >= frame.area.x &&
       drag_cursor_y >= frame.area.y &&
       drag_cursor_y < frame.area.y + frame.area.height

      frame.render_widget(
        tui.paragraph(
          text: drag_count_text,
          alignment: :left,
          wrap: false,
          style: tui.style(
            fg: settings.theme_item(:selected_row_foreground),
            bg: settings.theme_item(:selected_row_background),
            modifiers: [:reversed]
          )
        ),
        RatatuiRuby::Layout::Rect.new(
          cursor_x, drag_cursor_y, drag_count_text.length, 1
        )
      )
    end
  end

  def two_of_a_kind_draw_animation_active?
    return false unless @current_study_mode == :two_of_a_kind
    return false unless @two_of_a_kind_draw_animation_until

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    now < @two_of_a_kind_draw_animation_until
  end

  def handle_two_of_a_kind_pending_turn
    return unless @current_study_mode == :two_of_a_kind
    return if @two_of_a_kind_game_over
    return if @two_of_a_kind_waiting_for_answer

    # Wait for the current draw animation to finish.
    if @two_of_a_kind_draw_animation_until
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return if now < @two_of_a_kind_draw_animation_until

      @two_of_a_kind_draw_animation_until = nil
      @two_of_a_kind_draw_animation_player = nil
    end

    @two_of_a_kind_pending_refills ||= []

    # Handle all required draws first.
    until @two_of_a_kind_pending_refills.empty?
      player = @two_of_a_kind_pending_refills.shift

      hand = player == :user ? @user_hand : @computer_hand

      next unless hand.empty?
      next if @two_of_a_kind_deck.empty?

      draw_card_and_check_pairs(hand, player)

      # log_two_of_a_kind_state(
      #  'AANVULLING AFGEROND',
      #  speler: player,
      #  beurt_behouden_door: @two_of_a_kind_active_player
      # )

      # Continue drawing if the card immediately forms a pair.
      queue_two_of_a_kind_empty_hand(hand, player)

      update_two_of_a_kind_header_and_context
      check_two_of_a_kind_game_over
      return
    end

    # The computer may start only when it is actually its turn.
    return unless @two_of_a_kind_computer_turn_pending
    return unless @two_of_a_kind_active_player == :computer

    execute_two_of_a_kind_computer_turn
  end

  def poll_application_event(tui)
    is_study_session_running = defined?(@current_study_mode) && %i[drill verb_table_drill spot_the_differences quiz multiple_choice memory two_of_a_kind].include?(@current_study_mode)

    is_input_active = %i[command_mode popup].include?(@active_focus) || (defined?(@popup) && @popup&.active?)

    if two_of_a_kind_draw_animation_active?
      # Render again every 40 ms while the timer is running.
      tui.poll_event(timeout: 0.04)
    elsif @tree_drag_selecting || @table_drag_selecting
      tui.poll_event(timeout: 0.005)
    elsif is_input_active ||
          (defined?(@spinner_countdown) && @spinner_countdown.to_i > 0) ||
          (@view_switch_animation_expires_at && Process.clock_gettime(Process::CLOCK_MONOTONIC) < @view_switch_animation_expires_at)
      # Poll at a 0.1-second fractional tick rate. This forces the loop to check
      # your SoftwareCursor monotonic clock continuously, rendering a perfectly
      # smooth, fluid 0.5-second blink cycle without delaying user keystrokes!
      tui.poll_event(timeout: 0.05)
    elsif is_study_session_running
      # Keep study-session clocks and status updates responsive even without input.
      tui.poll_event(timeout: 0.05)
    else
      # Idle energy-saving state (Library-tree/table): drop back to hours anchor
      current_timeout = @status_message ? 0.1 : 0.2
      tui.poll_event(timeout: current_timeout)
    end
  end

  def process_application_event(event)
    return if CliHandler.options[:no_mouse] && event.is_a?(RatatuiRuby::Event::Mouse)

    # A manual update prompt is modal: ignore mouse input until it is answered
    # or the update operation has completed.
    if (@manual_update_pending || @awaiting_update_confirmation || @update_execution_pending) &&
       event.is_a?(RatatuiRuby::Event::Mouse)
      return false
    end

    difficulty_choice_pending =
      defined?(@test_awaiting_difficulty) && @test_awaiting_difficulty

    # A pending difficulty prompt owns mouse input. Preserve the prompt until
    # the user chooses a level or explicitly closes the study session.
    if event in { type: :mouse, kind: 'down' }
      unless difficulty_choice_pending
        @status_message = nil
        @status_message_expires_at = nil
      end
    end

    if difficulty_choice_pending &&
       (event in {
         type: :mouse, kind: 'down',
         button: mouse_button, x: mouse_x, y: mouse_y
       })
      if mouse_button == 'left' &&
         @active_focus == :study_focus_mode &&
         @current_study_mode &&
         !(@popup&.active?) &&
         mouse_y.zero? &&
         mouse_x >= frame_width_for_study_close_hitbox
        handle_study_session_exit(:escape, [], true)
        return false
      end

      if mouse_button == 'left'
        difficulty_region = Array(@status_message_mouse_regions).find do |item|
          mouse_x >= item[:x] && mouse_x < item[:x] + item[:width] &&
            mouse_y >= item[:y] && mouse_y < item[:y] + item[:height]
        end
        handle_study_difficulty_input(difficulty_region[:value], AppConfig.settings) if difficulty_region
      end

      # All other mouse clicks (including non-left clicks) are inert.
      return false
    end

    case event
    in { type: :mouse,   kind: 'down', button: 'left', x:, y:, **mouse_data } if
      @popup&.active? && @popup.active_popup[:type] != :context_menu

      popup = @popup.active_popup

      if popup[:form_context_menu]
        handle_form_context_menu_mouse_click(x, y)
        return false
      end

      close_region = popup[:mouse_close_region]

      if close_region &&
         x >= close_region[:x] &&
         x < close_region[:x] + close_region[:width] &&
         y >= close_region[:y] &&
         y < close_region[:y] + close_region[:height]

        # Preserve the menu origin before the popup handler can clear it.
        # Mouse close must pin both Help and About submenus exactly like Escape.
        return_to_menu = @focus_before_help == :menu
        handle_popup_input(:escape)
        if return_to_menu
          @active_focus = :menu
          @last_focus = @menu_origin_focus || :tree
          # Keep the menu and submenu selection that opened the popup, matching
          # the existing Escape behavior.
          @menu_dropdown_open = true
          @menu_submenu_pinned = true
          # The menu origin has been restored; do not let the next popup
          # inherit the previous Help/About focus context.
          @focus_before_help = nil
        elsif @verb_table_view_active == true
          # Closing a popup with its mouse close control must return keyboard
          # focus to the verb table, just like closing it with Escape.
          @active_focus = :table
          @last_focus = :table
        end
        return false
      end

      hint_key_region = Array(popup[:mouse_hint_key_regions]).find do |region|
        x >= region[:x] && x < region[:x] + region[:width] &&
          y >= region[:y] && y < region[:y] + region[:height]
      end
      if hint_key_region
        handle_popup_input(hint_key_region[:key])
        return false
      end

      if handle_form_popup_checkbox_mouse_click(x, y)
        return false
      end

      if handle_form_popup_input_mouse_click(
           x, y, shift: Array(mouse_data[:modifiers]).map(&:to_s).any? { |mod| mod.downcase == 'shift' }
         )
        return false
      end

      topic_rows = popup[:mouse_help_topic_rows] || []

      clicked_topic = topic_rows.find do |region|
        x >= region[:x] &&
          x < region[:x] + region[:width] &&
          y == region[:y]
      end

      if clicked_topic
        switch_help_tab(popup, clicked_topic[:number])
        return false
      end

      back_region = popup[:mouse_back_region]

      if back_region &&
         x >= back_region[:x] &&
         x < back_region[:x] + back_region[:width] &&
         y >= back_region[:y] &&
         y < back_region[:y] + back_region[:height]

        switch_help_tab(
          popup,
          '1'
        )
        return false
      end

      @tree_long_press_started_at = nil
      @tree_long_press_path = nil
      @tree_long_press_triggered = false
      false

    in { type: :mouse, kind: 'scroll_up' } if
      @popup&.active? && @popup.active_popup[:type] == :context_menu
      # Context menus are modal for scrolling; never scroll the panel underneath.
      false

    in { type: :mouse, kind: 'scroll_down' } if
      @popup&.active? && @popup.active_popup[:type] == :context_menu
      false

    in { type: :mouse, kind: 'scroll_up', x:, y: } if
      @popup&.active? && @popup.active_popup[:type] != :context_menu

      popup = @popup.active_popup
      region = popup[:mouse_scroll_region]

      if region &&
         %i[help study_session_help].include?(popup[:type]) &&
         x >= region[:x] && x < region[:x] + region[:width] &&
         y >= region[:y] && y < region[:y] + region[:height]

        handle_mouse_help_scroll(popup, :up)
      end

      @tree_long_press_started_at = nil
      @tree_long_press_path = nil
      @tree_long_press_triggered = false
      false

    in { type: :mouse, kind: 'scroll_down', x:, y: } if
      @popup&.active? && @popup.active_popup[:type] != :context_menu

      popup = @popup.active_popup
      region = popup[:mouse_scroll_region]

      if region &&
         %i[help study_session_help].include?(popup[:type]) &&
         x >= region[:x] && x < region[:x] + region[:width] &&
         y >= region[:y] && y < region[:y] + region[:height]

        handle_mouse_help_scroll(popup, :down)
      end

      @tree_long_press_started_at = nil
      @tree_long_press_path = nil
      @tree_long_press_triggered = false
      false

    in { type: :mouse, kind:, x:, y: } if
      %w[move moved].include?(kind) &&
      @popup&.active? &&
      @popup.active_popup[:type] == :form &&
      @popup.active_popup[:form_heading] == 'Cloudflare'

      popup = @popup.active_popup
      region = popup[:mouse_form_heading_region]
      popup[:cloudflare_tooltip_visible] = !!(
        region &&
        x >= region[:x] && x < region[:x] + region[:width] &&
        y >= region[:y] && y < region[:y] + region[:height]
      )
      false

    in { type: :mouse, kind:, x:, y: } if
      %w[move moved].include?(kind) &&
      @popup&.active? &&
      @popup.active_popup[:type] == :context_menu &&
      %i[table tree].include?(@popup.active_popup[:context_menu_source])

      popup = @popup.active_popup
      items = popup[:items] || []
      actions = popup[:actions] || []
      x0 = popup[:x].to_i
      y0 = popup[:y].to_i
      longest_item_width = items.reject { |item| item == :separator }
                                .map { |item| Unicode::DisplayWidth.of(item.to_s) }
                                .max || 0
      title_width = Unicode::DisplayWidth.of(popup[:title].to_s)
      menu_width = [longest_item_width + 4, title_width + 4].max

      submenu_items = popup[:submenu_items] || []
      submenu_x = popup[:submenu_x] || (x0 + menu_width - 1)
      submenu_y = popup[:submenu_y] || (y0 + 1 + popup[:selected_index].to_i)
      submenu_width = popup[:submenu_width] ||
                      ((submenu_items.map { |item| Unicode::DisplayWidth.of(item.to_s) }.max || 0) + 4)

      pointer_in_submenu =
        !submenu_items.empty? &&
        x >= submenu_x && x < submenu_x + submenu_width &&
        y >= submenu_y && y < submenu_y + submenu_items.length + 2

      if pointer_in_submenu
        submenu_index = y - submenu_y - 1
        if submenu_index >= 0 && submenu_index < submenu_items.length
          popup[:submenu_selected_index] = submenu_index
          popup[:submenu_hovered] = true
        end
      else
        index = y - y0 - 1
        pointer_in_menu =
          x >= x0 && x < x0 + menu_width &&
          index >= 0 && index < items.length

        if pointer_in_menu && items[index] != :separator
          popup[:selected_index] = index
          selected_action = actions[index]

          if %i[sort_submenu study_submenu].include?(selected_action)
            configure_context_menu_submenu(popup, selected_action)
          else
            popup[:submenu_items] = []
            popup[:submenu_actions] = []
            popup[:submenu_hovered] = false
          end
        elsif !pointer_in_menu
          popup[:submenu_items] = []
          popup[:submenu_actions] = []
          popup[:submenu_hovered] = false
        end
      end

      false

    in { type: :mouse, kind: 'drag', button: 'left', x:, y: } if
      @popup&.active? && @popup.active_popup[:type] == :form
      handle_form_popup_input_mouse_drag(x, y)
      false

    in { type: :mouse, kind: 'up', button: 'left' } if
      @popup&.active? && @popup.active_popup[:type] == :form
      end_form_popup_input_mouse_selection
      false

    in { type: :mouse, kind: 'down', button: 'middle', x:, y: }
      handle_study_session_middle_click(x, y)
      false

    in { type: :mouse, kind: 'down', button: 'right', x:, y: } if active_form_popup?
      # Form popups are the topmost layer and own their input-field context menu.
      handle_form_popup_context_menu(x, y)
      false

    in { type: :mouse, kind: 'down', button: 'right', x:, y: } if @popup&.active?
      # Context menus own right-click input. A right-click inside the menu
      # leaves it untouched; outside it closes the menu and may open a new
      # context menu on the underlying tree or table.
      if @popup.active_popup[:type] == :context_menu
        popup = @popup.active_popup
        items = popup[:items] || []
        x0 = popup[:x].to_i
        y0 = popup[:y].to_i
        menu_width = (items.reject { |item| item == :separator }
                           .map { |item| Unicode::DisplayWidth.of(item.to_s) }.max || 0) + 4
        in_menu = x >= x0 && x < x0 + menu_width &&
                  y >= y0 && y < y0 + items.length + 2

        submenu_items = popup[:submenu_items] || []
        submenu_x = popup[:submenu_x] || (x0 + menu_width - 1)
        submenu_y = popup[:submenu_y] || (y0 + 1 + popup[:selected_index].to_i)
        submenu_width = popup[:submenu_width] ||
                        ((submenu_items.map { |item| Unicode::DisplayWidth.of(item.to_s) }.max || 0) + 4)
        in_submenu = !submenu_items.empty? &&
                     x >= submenu_x && x < submenu_x + submenu_width &&
                     y >= submenu_y && y < submenu_y + submenu_items.length + 2

        unless in_menu || in_submenu
          @popup.close
          if mouse_inside_region?(@table_panel_mouse_region, x, y)
            handle_mouse_table_context_menu(x, y)
          elsif mouse_inside_region?(@tree_mouse_region, x, y)
            handle_mouse_tree_context_menu(x, y)
          end
        end
      end
      false

    in { type: :mouse, kind: 'down', button: 'right', x:, y: } if
      @active_focus == :study_focus_mode
      # Study sessions no longer expose a right-click context menu.
      false

    in { type: :mouse, kind: 'down', button: 'right', x:, y: }
      if mouse_inside_region?(@table_panel_mouse_region, x, y)
        handle_mouse_table_context_menu(x, y)
      elsif mouse_inside_region?(@tree_mouse_region, x, y)
        handle_mouse_tree_context_menu(x, y)
      end
      false

    in { type: :key, code: key_code, modifiers: raw_mods }
      _consumed = process_key_input(
        key_code,
        Array(raw_mods).map(&:to_s)
      )

      if quit_requested?
        AppConfig.settings.save
        true
      else
        false
      end

    in { type: :key, code: key_code }
      _consumed = process_key_input(key_code, [])

      if quit_requested?
        AppConfig.settings.save
        true
      else
        false
      end


    in { type: :mouse, kind: 'down', button: 'left', x:, y:, modifiers: raw_mods }
      # Any left-click on the startup screen continues to the main Tree view.
      if @active_focus == :startup_screen
        handle_startup_screen_input(:continue)
        return false
      end

      # The × in the study-session title bar is the direct close control.
      if @active_focus == :study_focus_mode &&
         @current_study_mode &&
         !(@popup&.active?) &&
         y.zero? &&
         x >= frame_width_for_study_close_hitbox
        handle_study_session_exit(:escape, [], true)
        return false
      end

      # A running exercise must regain keyboard/mouse focus before its
      # mode-specific click handler checks focus. Never steal input from a modal
      # popup.
      if @current_study_mode && !(@popup&.active?)
        @active_focus = :study_focus_mode
        @last_focus = :study_focus_mode
      end

      # Any left-click closes a completed exercise, consistently across all
      # study modes, including Spot the Differences.
      if @current_study_mode && @test_finished_waiting == true && !(@popup&.active?)
        handle_study_session_exit('enter', [], false)
        return false
      end

      # While difficulty is pending, only the explicit 1/2/3 markers in
      # the status bar may accept a mouse choice. Every other click is ignored
      # so it cannot dismiss the prompt or accidentally start the exercise.
      if @active_focus == :study_focus_mode &&
         defined?(@test_awaiting_difficulty) && @test_awaiting_difficulty &&
         %i[quiz multiple_choice spot_the_differences].include?(@current_study_mode)
        difficulty_region = Array(@status_message_mouse_regions).find do |item|
          x >= item[:x] && x < item[:x] + item[:width] &&
            y >= item[:y] && y < item[:y] + item[:height]
        end

        if difficulty_region
          handle_study_difficulty_input(difficulty_region[:value], AppConfig.settings)
        end
        return false
      end

      # Quiz uses the whole study canvas for answer reveal. Route its click
      # before tree/table hit-testing so the underlying panels cannot consume it.
      if @current_study_mode == :quiz
        @active_focus = :study_focus_mode
        @last_focus = :study_focus_mode
        handle_quiz_input('space')
        return false
      end

      if @active_focus == :study_focus_mode &&
         @current_study_mode == :spot_the_differences &&
         handle_mouse_spot_the_differences_click(x, y)
        return false
      end

      if @active_focus == :study_focus_mode &&
         @current_study_mode == :verb_table_drill &&
         handle_mouse_verb_table_drill_click(x, y)
        return false
      end

      if @active_focus == :study_focus_mode &&
         @current_study_mode == :multiple_choice &&
         handle_multiple_choice_mouse_click(x, y)
        return false
      end

      if @active_focus == :study_focus_mode && @current_study_mode == :memory
        if @test_finished_waiting == true
          # Any click on the completed Play-memory screen closes the session.
          handle_study_session_exit('enter', [], false)
        else
          # Play-memory owns every left-click during the session. Only clicks
          # on an actual card trigger a flip; clicks elsewhere must not fall
          # through to the underlying Tree or Table and steal study focus.
          handle_mouse_play_memory_click(x, y)
        end
        return false
      end

      if @active_focus == :study_focus_mode &&
         @current_study_mode == :two_of_a_kind &&
         handle_mouse_two_of_a_kind_click(x, y)
        return false
      end

      # Every active exercise owns mouse input, even if a previous panel
      # interaction left focus on the Tree or Table. Restore study focus before
      # any underlying panel can receive the click.
      if @current_study_mode && !(@popup&.active?)
        @active_focus = :study_focus_mode
        @last_focus = :study_focus_mode

        if @test_finished_waiting == true
          handle_study_session_exit('enter', [], false)
        elsif @current_study_mode == :drill
          handle_mouse_drill_click(x, y)
        end

        return false
      end

      if @active_focus != :study_focus_mode &&
         !@current_study_mode &&
         !(@popup&.active? && @popup.active_popup[:type] == :context_menu) &&
         mouse_inside_region?(@bottom_mouse_region, x, y)
        focus_before_switch = @active_focus
        # Preserve the panel that owned focus before the command line was
        # activated with the mouse, just as the ':' keyboard shortcut does.
        if %i[tree table].include?(focus_before_switch)
          @menu_origin_focus = focus_before_switch
          @cockpit_panel_anchor = focus_before_switch
        end
        @sort_indicator_visible = false if @active_focus == :table
        @active_focus = :command_mode
        @last_focus = :command_mode
        @command_mode_visible = true
        finalize_mouse_panel_switch(focus_before_switch) if focus_before_switch != @active_focus
        return false
      end

      if @popup&.active? && @popup.active_popup[:type] == :context_menu
        popup = @popup.active_popup

        if popup[:context_menu_source] == :form
          handle_form_context_menu_mouse_click(x, y)
          return false
        end

        if popup[:context_menu_source] == :verb_table_selector
          items = popup[:items] || []
          x0 = popup[:x].to_i
          y0 = popup[:y].to_i
          width = items.map { |item| Unicode::DisplayWidth.of(item.to_s) }.max.to_i + 4
          index = y - y0 - 1

          if x >= x0 && x < x0 + width - 1 && index >= 0 && index < items.length
            language = popup[:verb_table_languages]&.[](index)
            table_id = popup[:verb_table_table_ids]&.[](index)
            @popup.close
            table_id ? select_verb_table_by_id(table_id) : apply_selected_verb_table_language(language)
            @cockpit_panel_anchor = nil
            @menu_origin_focus = nil
            @menu_dropdown_open = false
            @active_submenu_idx = 0
          else
            @popup.close
            @active_focus = :table
            @last_focus = :table
            @cockpit_panel_anchor = nil
            @menu_origin_focus = nil
            @menu_dropdown_open = false
            @active_submenu_idx = 0
          end
          return false
        end

        if popup[:context_menu_source] == :study_session
          items = popup[:items] || []
          x0 = popup[:x].to_i
          y0 = popup[:y].to_i
          width = items.map { |item| item.to_s.length }.max.to_i + 4
          index = y - y0 - 1

          if x >= x0 && x < x0 + width - 1 && index == 0
            @popup.close
            @active_focus = :study_focus_mode
            handle_study_session_exit(:escape, [], true)
          else
            @popup.close
            @active_focus = :study_focus_mode
            @last_focus = :study_focus_mode
          end
          return false
        end

        if popup[:context_menu_source] == :table
          items = popup[:items] || []
          x0 = popup[:x].to_i
          y0 = popup[:y].to_i
          width = items.map { |item| item.to_s.length }.max.to_i + 4
          index = y - y0 - 1

          submenu_items = popup[:submenu_items] || []
          submenu_x = popup[:submenu_x] || (x0 + width - 1)
          submenu_y = popup[:submenu_y] || (y0 + 1 + popup[:selected_index].to_i)
          submenu_width = popup[:submenu_width] ||
                          (submenu_items.map { |item| item.to_s.length }.max.to_i + 4)

          if !submenu_items.empty? &&
             x >= submenu_x && x < submenu_x + submenu_width - 1 &&
             y - submenu_y - 1 >= 0 &&
             y - submenu_y - 1 < submenu_items.length

            submenu_index = y - submenu_y - 1
            submenu_action = popup[:submenu_actions][submenu_index]

            @popup.close
            @active_focus = :table
            @last_focus = :table

            if popup[:actions][popup[:selected_index]] == :sort_submenu
              handle_table_sorting(submenu_action)
            elsif popup[:actions][popup[:selected_index]] == :study_submenu
              process_key_input(submenu_action, ['alt'])
            end

          elsif x >= x0 && x < x0 + width - 1 &&
                index >= 0 && index < items.length &&
                items[index] != :separator

            selected_action = popup[:actions][index]
            popup[:selected_index] = index

            if %i[sort_submenu study_submenu].include?(selected_action)
              configure_context_menu_submenu(popup, selected_action)
              return false
            end

            disabled_actions = popup[:disabled_actions] || []

            unless disabled_actions.include?(selected_action)
              @popup.close
              @active_focus = :table
              @last_focus = :table

              selected_row = @context_menu_table_index || @table_state&.selected

              case selected_action
              when :verb_table_select
                table_id = popup[:verb_table_ids]&.[](index)
                if @library&.select_verb_table(table_id)
                  AppConfig.settings.last_selected_verb_table_id = table_id
                  AppConfig.settings.save
                  @table_state.select(0) if @table_state && @library.selected_verb_table&.verbs&.any?
                  @table_viewport_offset = 0
                  @normal_page_viewport_start = 0
                end
              when :verb_table_new
                show_new_verb_table_popup
              when :add
                handle_table_mutation('a', [], :table, selected_row)
              when :edit
                handle_table_mutation('e', [], :table, selected_row)
              when :delete
                if popup[:verb_table_context]
                  table = @library&.selected_verb_table
                  verbs = table&.verbs
                  displayed_verbs = active_cards_for_table
                  selected_verb = displayed_verbs&.[](selected_row) if selected_row.is_a?(Integer)
                  if table && selected_verb && verbs&.include?(selected_verb)
                    allow_snapshot! if respond_to?(:allow_snapshot!)
                    save_history_snapshot if respond_to?(:save_history_snapshot)
                    verbs.delete(selected_verb)
                    @library_dirty = true
                    remaining_count = active_cards_for_table.length
                    @table_state.select(remaining_count.zero? ? nil : [selected_row - 1, remaining_count - 1].min)
                  end
                else
                  handle_card_deletion(:backspace, false)
                end
              when :reset
                perform_reset
              when :dedup
                perform_dedup
              when :search
                trigger_context_menu_search_replace(false)
              when :replace
                trigger_context_menu_search_replace(true)
              when :generate_contexts
                request_deck_context_generation unless popup[:verb_table_context]
              when :study
                start_verb_table_drill(AppConfig.settings) if popup[:verb_table_context]
              when :fill_verb_meanings
                request_verb_table_meaning_fill if popup[:verb_table_context]
              when :play
                if popup[:verb_table_context]
                  table = @library&.selected_verb_table
                  handle_table_speech({ cards_list: Array(table&.verbs), selected_row: selected_row })
                else
                  cards = active_cards_for_table
                  card = cards && cards[selected_row]
                  speak_term(card.term) if card
                end
              when :undo
                handle_undo_redo_shortcuts('z', true, false)
              when :redo
                handle_undo_redo_shortcuts('y', true, false)
              end
            end

          else
            @mouse_x = x
            @mouse_y = y
            @mouse_hover_active = true

            @popup.close
            if @awaiting_verb_meaning_fill
              @active_focus = :command_mode
              @last_focus = :table
            else
              @active_focus = :table
              @last_focus = :table
            end
            @context_menu_node = nil

            if mouse_inside_region?(@tree_mouse_region, x, y)
              handle_mouse_tree_click(x, y, Array(raw_mods))
            elsif mouse_inside_region?(@table_panel_mouse_region, x, y)
              handle_mouse_table_click(x, y, Array(raw_mods))
            else
              handle_mouse_menu_click(x, y)
            end
          end

          return false
        end

        items = popup[:items] || []

        x0 = popup[:x].to_i
        y0 = popup[:y].to_i
        width = items.map { |item| item.to_s.length }.max.to_i + 4

        submenu_items = popup[:submenu_items] || []

        submenu_clicked = false

        unless submenu_items.empty?
          submenu_x = popup[:submenu_x] || (x0 + width - 1)
          submenu_y = popup[:submenu_y] || (y0 + 1 + popup[:selected_index].to_i)
          submenu_width = popup[:submenu_width] ||
                          (submenu_items.map { |item| item.to_s.length }.max.to_i + 4)

          submenu_index = y - submenu_y - 1

          if x >= submenu_x && x < submenu_x + submenu_width - 1 &&
             submenu_index >= 0 && submenu_index < submenu_items.length

            study_key = popup[:submenu_actions][submenu_index]
            selected_node = @context_menu_node

            @popup.close
            @active_focus = :tree
            @last_focus = :tree
            @context_menu_node = nil

            @tree.selected_path = selected_node[:path]
            sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)

            process_key_input(study_key, ['alt'])

            # De muisklik heeft de study-actie al gestart; verwerk deze klik
            # niet nogmaals als invoer voor de nieuw geopende studiesessie.
            return false
          end
        end

        index = y - y0 - 1

        if !submenu_clicked && x >= x0 && x < x0 + width - 1 &&
           index >= 0 && index < items.length &&
           items[index] != :separator

          popup[:selected_index] = index

          selected_action = popup[:actions][index]
          disabled_actions = popup[:disabled_actions] || []

          # Een uitgeschakeld menu-item doet niets en laat het menu open.
          unless disabled_actions.include?(selected_action)
            selected_node = @context_menu_node

            @popup.close
            @active_focus = :tree
            @last_focus = :tree
            @context_menu_node = nil

            case selected_action
            when :add
              execute_tree_add(selected_node)
            when :rename
              trigger_rename_popup('R', selected_node)
            when :delete
              handle_tree_delete_key
            when :reset
              perform_reset
            when :dedup
              perform_dedup
            when :search
              trigger_context_menu_search_replace(false)
            when :replace
              trigger_context_menu_search_replace(true)
            when :undo
              handle_undo_redo_shortcuts('z', true, false)
            when :redo
              handle_undo_redo_shortcuts('y', true, false)
            when :generate_tree_contexts
              request_tree_context_generation
            when :toggle_expand
              @selected_tree_paths = []
              selected_index = @tree.visible_nodes.index do |item|
                item[:path] == selected_node[:path]
              end
              @tree_state.select(selected_index) unless selected_index.nil?
              @tree.selected_path = selected_node[:path]

              @tree.toggle_expand(selected_node[:path])
              @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
              sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)
            end
          end

        else
          @mouse_x = x
          @mouse_y = y
          @mouse_hover_active = true

          clicked_inside_tree = mouse_inside_region?(@tree_mouse_region, x, y)
          clicked_inside_table = mouse_inside_region?(@table_panel_mouse_region, x, y)

          @popup.close
          @context_menu_node = nil

          # Quiz owns every left-click while active, regardless of which
          # panel previously held focus or where the click lands.
          if @current_study_mode == :quiz
            @active_focus = :study_focus_mode
            @last_focus = :study_focus_mode
            handle_quiz_input('space')
            return false
          end

          # Play-memory's completed screen must close on a click before the
          # underlying Tree/Table hitboxes can consume the event.
          if @active_focus == :study_focus_mode &&
             @current_study_mode == :memory &&
             @test_finished_waiting == true
            handle_study_session_exit('enter', [], false)
            return false
          end

          # A running study session owns input. Clicks on the underlying Tree
          # or Table must not transfer focus and turn study keys into mutations
          # (for example, 'a' adding a deck while Play-memory is active).
          if @current_study_mode && (clicked_inside_tree || clicked_inside_table)
            @active_focus = :study_focus_mode
            @last_focus = :study_focus_mode
            return false
          end

          if clicked_inside_tree && @current_study_mode != :drill
            @active_focus = :tree
            @last_focus = :tree
            handle_mouse_tree_click(x, y, Array(raw_mods))
            return false
          end

          # A running Drill owns mouse input; a stale Tree hitbox must not
          # steal focus from the study session.
          @active_focus = :study_focus_mode if @current_study_mode == :drill

          # Klik buiten Tree: laat dezelfde muisklik normaal verwerken.
          @active_focus = @last_focus || :tree unless @current_study_mode == :drill

          handled = handle_mouse_menu_click(x, y)

          unless handled
            if @active_focus == :study_focus_mode &&
               @test_finished_waiting == true
              handle_study_session_exit('enter', [], false)
            elsif @active_focus == :study_focus_mode &&
                  @current_study_mode == :drill
              handle_mouse_drill_click(x, y)
            else
              tree_handled = handle_mouse_tree_click(x, y, Array(raw_mods))

              unless tree_handled
                if @active_focus == :study_focus_mode &&
                   @test_finished_waiting == true
                  handle_study_session_exit('enter', [], false)
                elsif @active_focus == :study_focus_mode &&
                      @current_study_mode == :quiz
                  handle_quiz_input('space')
                else
                  handle_mouse_table_click(x, y, Array(raw_mods))
                end
              end
            end
          end

          return false
        end

        false
      else
        handled = handle_mouse_menu_click(x, y)

        unless handled
          if @active_focus == :study_focus_mode &&
             @test_finished_waiting == true
            handle_study_session_exit('enter', [], false)
          elsif @active_focus == :study_focus_mode &&
                @current_study_mode == :drill
            # The active Drill owns mouse input. Do not let the Tree's
            # previously rendered hitbox change focus during the session.
            handle_mouse_drill_click(x, y)
          else
            tree_handled = handle_mouse_tree_click(x, y, Array(raw_mods))

            if tree_handled
              @tree_long_press_started_at =
                Process.clock_gettime(Process::CLOCK_MONOTONIC)

              @tree_long_press_path = @tree&.selected_path
              @tree_long_press_triggered = false
            else
              @tree_long_press_started_at = nil
              @tree_long_press_path = nil
              @tree_long_press_triggered = false

              if @active_focus == :study_focus_mode &&
                 @test_finished_waiting == true
                handle_study_session_exit('enter', [], false)
              elsif @active_focus == :study_focus_mode &&
                    @current_study_mode == :quiz
                handle_quiz_input('space')
              else
                handle_mouse_table_click(x, y, Array(raw_mods))
              end
            end
          end
        end

        false
      end

    in { type: :mouse, kind: 'up', button: 'left' }
      complete_tree_mouse_click
      table_drop_target_path = @table_move_drop_target_path
      tree_drop_target_path = @tree_move_drop_target_path

      if @tree_move_dragging && tree_drop_target_path
        moved_count = move_selected_tree_items(tree_drop_target_path)

        if moved_count.positive?
          @tree.refresh_nodes if @tree&.respond_to?(:refresh_nodes)
          sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)

          @active_focus = :tree
          @last_focus = :tree
        end
      elsif @table_move_dragging && table_drop_target_path
        moved_count = move_selected_table_cards_to_deck(table_drop_target_path)

        if moved_count.positive?
          @tree.refresh_nodes if @tree&.respond_to?(:refresh_nodes)
          sync_indices_from_tree_path if respond_to?(:sync_indices_from_tree_path)

          @active_focus = :table
          @last_focus = :table
        end
      end

      if @table_move_dragging &&
         table_drop_target_path.nil? &&
         @table_move_drag_start_index

        @selected_table_rows = []
        @selection_anchor = nil
        @table_shift_selection_active = false
      end

      @tree_drag_selecting = false
      @tree_drag_anchor = nil
      @tree_drag_last_index = nil

      @table_drag_selecting = false
      @table_single_drag_pending = false
      @table_drag_anchor = nil
      @table_drag_last_index = nil

      @tree_move_dragging = false
      @tree_move_drag_start_path = nil
      @tree_move_drop_target_path = nil

      @table_move_dragging = false
      @table_move_drag_start_index = nil
      @table_move_drop_target_path = nil

      @tree_long_press_started_at = nil
      @tree_long_press_path = nil
      @tree_long_press_triggered = false
      false

    in { type: :mouse, kind: 'drag', button: 'left', x:, y: }
      @tree_click_pending_path = nil
      @tree_long_press_started_at = nil
      @tree_long_press_path = nil
      @tree_long_press_triggered = false

      if @table_single_drag_pending &&
         mouse_inside_region?(@tree_mouse_region, x, y)

        # Direct naar Tree: één kaart verplaatsen, zonder selectiemarker.
        drag_start_index = @table_drag_anchor
        @selected_table_rows = [drag_start_index] unless drag_start_index.nil?

        @table_single_drag_pending = false
        @table_drag_selecting = false
        @table_move_dragging = true
        @table_move_drag_start_index = drag_start_index

        @table_drag_anchor = nil
        @table_drag_last_index = nil

        handle_mouse_table_move_drag(x, y)

      elsif @table_single_drag_pending &&
            mouse_inside_region?(@table_rows_mouse_region, x, y)

        # Beweging binnen Table: gewone drag-select wordt actief.
        handle_mouse_table_drag(x, y)

      elsif @table_drag_selecting &&
            mouse_inside_region?(@tree_mouse_region, x, y)

        # Table → Tree na gewone drag-select: alleen de startkaart verplaatsen.
        drag_start_index = @table_drag_anchor
        @selected_table_rows = [drag_start_index] unless drag_start_index.nil?

        @table_drag_selecting = false
        @table_single_drag_pending = false
        @table_drag_anchor = nil
        @table_drag_last_index = nil

        @table_move_dragging = true
        @table_move_drag_start_index = drag_start_index

        handle_mouse_table_move_drag(x, y)

      elsif @table_move_dragging
        handle_mouse_table_move_drag(x, y)

      elsif @tree_move_dragging
        handle_mouse_tree_move_drag(x, y)

      elsif @tree_drag_selecting &&
            !mouse_inside_region?(@tree_mouse_region, x, y)

        @tree_drag_selecting = false
        @tree_drag_anchor = nil
        @tree_drag_last_index = nil
        @selected_tree_paths = []
        reset_tree_shift_selection

        @tree_move_dragging = true
        @tree_move_drag_start_path = @tree.selected_path&.dup

        handle_mouse_tree_move_drag(x, y)

      else
        tree_drag_handled = handle_mouse_tree_drag(x, y)
        handle_mouse_table_drag(x, y) unless tree_drag_handled
      end

      false

    in { type: :mouse, kind: 'moved', x:, y: }
      if @active_focus == :study_focus_mode && @current_study_mode == :memory
        handle_mouse_play_memory_hover(x, y)
      elsif @active_focus == :study_focus_mode && @current_study_mode == :spot_the_differences
        handle_mouse_spot_the_differences_hover(x, y)
      elsif @active_focus == :study_focus_mode && @current_study_mode == :verb_table_drill
        handle_mouse_verb_table_drill_hover(x, y)
      elsif @active_focus == :study_focus_mode && @current_study_mode == :two_of_a_kind
        handle_mouse_two_of_a_kind_hover(x, y)
      elsif @active_focus == :study_focus_mode && @current_study_mode == :drill
        handle_mouse_drill_hover(x, y)
      elsif @menu_submenu_pinned && @menu_dropdown_open && @active_focus == :menu
        # A pinned submenu remains mouse-navigable even while a passive popup
        # is present; its own hit-testing takes precedence over panel hover.
        handle_mouse_menu_move(x, y)
      elsif @popup&.active? &&
            (@popup.active_popup[:type] == :context_menu || @popup.active_popup[:form_context_menu])
        handle_mouse_context_menu_hover(x, y)
      elsif @popup&.active? &&
            %i[help study_session_help].include?(@popup.active_popup[:type])
        # Help is a passive overlay: mouse movement must not change panel focus
        # or interfere with the selection underneath it.
        false
      else
        menu_handled = handle_mouse_menu_move(x, y)
        handle_mouse_hover(x, y) unless menu_handled
      end
      false

    in { type: :mouse, kind: 'scroll_up', x:, y: }
      @mouse_hover_active = false
      if @current_study_mode && !(@popup&.active?)
        @active_focus = :study_focus_mode
        @last_focus = :study_focus_mode
        case @current_study_mode
        when :verb_table_drill then handle_mouse_verb_table_drill_scroll(x, y, :up)
        when :spot_the_differences then nil
        when :drill then handle_mouse_drill_scroll(x, y, :up)
        when :two_of_a_kind then handle_mouse_two_of_a_kind_scroll(x, y, :up)
        when :memory then handle_mouse_play_memory_scroll(x, y, :up)
        end
        return false
      end
      handled = handle_mouse_tree_scroll(x, y, :up)
      handled ||= handle_mouse_table_scroll(x, y, :up)
      handled ||= handle_mouse_verb_table_drill_scroll(x, y, :up)
      handled ||= handle_mouse_drill_scroll(x, y, :up)
      handle_mouse_two_of_a_kind_scroll(x, y, :up) unless handled
      handle_mouse_play_memory_scroll(x, y, :up) unless handled
      false

    in { type: :mouse, kind: 'scroll_down', x:, y: }
      @mouse_hover_active = false
      if @current_study_mode && !(@popup&.active?)
        @active_focus = :study_focus_mode
        @last_focus = :study_focus_mode
        case @current_study_mode
        when :verb_table_drill then handle_mouse_verb_table_drill_scroll(x, y, :down)
        when :spot_the_differences then nil
        when :drill then handle_mouse_drill_scroll(x, y, :down)
        when :two_of_a_kind then handle_mouse_two_of_a_kind_scroll(x, y, :down)
        when :memory then handle_mouse_play_memory_scroll(x, y, :down)
        end
        return false
      end
      handled = handle_mouse_tree_scroll(x, y, :down)
      handled ||= handle_mouse_table_scroll(x, y, :down)
      handled ||= handle_mouse_verb_table_drill_scroll(x, y, :down)
      handled ||= handle_mouse_drill_scroll(x, y, :down)
      handle_mouse_two_of_a_kind_scroll(x, y, :down) unless handled
      handle_mouse_play_memory_scroll(x, y, :down) unless handled
      false

    else
      false
    end
  end

  def handle_study_session_middle_click(x, y)
    return false if @popup&.active?
    return false unless @current_study_mode

    @active_focus = :study_focus_mode
    @last_focus = :study_focus_mode

    case @current_study_mode
    when :drill
      return false unless mouse_inside_region?(@drill_mouse_region, x, y)

      handle_drill_input('tab')
    when :quiz
      handle_quiz_input('tab')
    when :spot_the_differences
      handle_spot_the_differences_input('tab')
    when :multiple_choice
      return false unless mouse_inside_region?(@multiple_choice_mouse_region, x, y)

      handle_multiple_choice_input('tab')
    when :two_of_a_kind
      handle_mouse_two_of_a_kind_middle_click(x, y)
    else
      false
    end
  end

  def quit_requested?
    @quit_requested == true
  end

  def locked_input_session?
    has_table_search = @search_matches && @search_matches.any?
    has_tree_search = defined?(@tree_search_matches) && @tree_search_matches && @tree_search_matches.any?
    is_replace_mode = (@active_focus == :replace_mode) ||
                      (defined?(@interactively_replacing) && @interactively_replacing == true)
    is_study_focus = (@active_focus == :study_focus_mode)

    has_table_search || has_tree_search || is_replace_mode || is_study_focus
  end

  def handle_test_start_transition
    return unless @test_starting

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    if @test_start_countdown.to_i.positive?
      return unless @test_start_countdown_deadline
      return if now < @test_start_countdown_deadline

      @test_start_countdown -= 1

      if @test_start_countdown.positive?
        @test_start_countdown_deadline = now + 1.0
        return
      end

      # Give zero its own visible frame before switching to the first question.
      @test_start_countdown_deadline = nil
      @test_start_zero_visible_until = now + 0.6
      return
    end

    return if @test_start_zero_visible_until && now < @test_start_zero_visible_until
    # The countdown has ended; also wait for the sound to finish.
    return if @test_start_sound_deadline && now < @test_start_sound_deadline

    @test_last_tick_time = now

    @test_start_sound = nil
    @test_start_sound_deadline = nil
    @test_start_countdown_deadline = nil
    @test_start_zero_visible_until = nil
    @test_starting = false
    @quiz_has_started = true if %i[quiz multiple_choice].include?(@current_study_mode)
  end

  def restore_terminal_state
    @terminal_image_renderer&.clear_terminal_image
    RatatuiRuby.disable_mouse_capture! if @mouse_capture_enabled && RatatuiRuby.respond_to?(:disable_mouse_capture!)
  rescue StandardError => e
    warn "\e[31mMouse cleanup failed:\e[0m #{e.message}"
  ensure
    sequences = +''

    # =========================================================================
    # FINAL RESIZE CLEANUP
    # 👉 \e[2J clears the active screen.
    # 👉 \e[3J clears the terminal's entire scrollback buffer (iTerm2-safe!).
    # 👉 \e[H moves the cursor back to the top-left corner at position 0,0.
    # =========================================================================
    # sequences << "\e[2J\e[3J\e[H"

    # Restore iTerm2/terminal settings.
    sequences << "\e[8h" # bidi-herordening bij afsluiten herstellen: terminal handles bidi, not the app
    # sequences << "\e[?2004l"  # Bracketed paste was not enabled here, so do not disable it unconditionally.
    # sequences << "\e[?1000l\e[?1002l\e[?1003l\e[?1006l\e[?1015l" # RatatuiRuby enables/disables mouse tracking. Use disable_mouse_capture! instead of unconditional reset sequences.
    # # 112 resets the cursor color to its default; it does not necessarily restore the color used before the app.
    # sequences << "\e]112\a"
    # Reset styles and make the cursor visible again.
    sequences << "\e[0m\e[?25h"

    $stdout.write(sequences)
    $stdout.flush

    @mouse_capture_enabled = false
    @kitty_keyboard_enabled = false
  end
end

# Install optional, low-overhead diagnostics before the app instance is created.
SlovoKladPerformanceDiagnostics.install!(RatatuiRubyApp)

# Start app
App = RatatuiRubyApp.new
App.run
