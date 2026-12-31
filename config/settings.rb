# require 'yaml' # already required in app.rb
require 'yaml'
require 'fileutils'
require 'tempfile'
require 'rbconfig'

module AppConfig
  MARKERS = {
    cross: { label: 'Cross', symbol: 'x' },
    block: { label: 'Block', symbol: '▪' },
    plus: { label: 'Plus', symbol: '+' },
    asterisk: { label: 'Asterisk', symbol: '*' }
  }.freeze

  LANGUAGES = {
    en: { label: 'English' },
    nl: { label: 'Nederlands' }
  }.freeze

  CORNERS = {
    plain: {
      label: 'Plain'
    },
    rounded: {
      label: 'Rounded'
    }
  }.freeze

  THEMES = {
    default: { label: 'Default' },
    bw: { label: 'Black & White' },
    cga: { label: 'Retro ANSI' },
    crt: { label: 'CRT' },
    amber: { label: 'Amber' },
    borland: { label: 'Borland' },
    ttx: { label: 'Teletext' },
    tos: { label: 'TOS' },
    c64: { label: 'c64' },
    terminal: { label: 'Terminal' }
  }.freeze

  # Defaults for marker_symbol, language and theme
  SETTINGS = {
    marker_symbol: :cross,
    language: :en,
    theme: :default,
    corner: :rounded,
    last_opened_filename: nil,
    startup_screen_font_name: 'tubes.flf',
    startup_screen_use_custom_logo: true,
    mouse_focus_on_hover: false,
    # collapsing_borders: true,
    study_strategy: :fronts_random # deze setting wordt niet opgeslagen; de gebruiker moet dit niet (nog) niet zelf kunnen aanpasen
  }.freeze

  APP_INFO_FILE = File.expand_path('../app_info.yml', __dir__).freeze
  APP_NAME = YAML.safe_load(
    File.read(APP_INFO_FILE),
    permitted_classes: [],
    aliases: false
  ).fetch('app_name').to_s.freeze
  LEGACY_CONFIG_FILE = File.expand_path('settings.yml', __dir__).freeze

  # Store user settings in the platform's standard per-user config directory.
  CONFIG_FILE = begin
    file_name = 'settings.yml'
    if Gem.win_platform?
      base_dir = ENV['APPDATA'] || File.join(Dir.home, 'AppData', 'Roaming')
      File.join(base_dir, APP_NAME, file_name)
    elsif RbConfig::CONFIG['host_os'] =~ /mac|darwin/i
      File.join(Dir.home, 'Library', 'Application Support', APP_NAME, file_name)
    else
      base_dir = ENV['XDG_CONFIG_HOME'] || File.join(Dir.home, '.config')
      File.join(base_dir, APP_NAME, file_name)
    end
  end.freeze

  # Ensure you can call AppConfig.settings from anywhere
  def self.settings
    @settings ||= Settings.new
  end
end

# The Settings class is only required for loading and saving the stettings
class Settings
  MAX_SETTINGS_FILE_SIZE = 1024 * 1024

  attr_accessor :selected_marker_symbol, :language, :theme, :corner, :collapsing_borders, :sounds,
                :spinner_enabled, :alternate_rows_enabled, :table_dividers_enabled, :study_strategy, :last_opened_filename,
                :custom_theme_name, :custom_theme_path, :startup_screen_font_name, :startup_screen_use_custom_logo,
                :mouse_focus_on_hover, :last_selected_verb_table_id, :handwritten_enabled
  attr_reader :corrupt_on_load

  def initialize
    @corrupt_on_load = false

    @selected_marker_symbol     = AppConfig::SETTINGS[:marker_symbol]
    @language                   = AppConfig::SETTINGS[:language]
    @theme                      = AppConfig::SETTINGS[:theme]
    @corner                     = AppConfig::SETTINGS[:corner]
    @collapsing_borders         = AppConfig::SETTINGS[:collapsing_borders]
    @mouse_focus_on_hover       = AppConfig::SETTINGS[:mouse_focus_on_hover]
    @study_strategy             = AppConfig::SETTINGS[:study_strategy]
    @last_opened_filename       = AppConfig::SETTINGS[:last_opened_filename]
    @last_selected_verb_table_id = nil
    @startup_screen_font_name   = AppConfig::SETTINGS[:startup_screen_font_name]
    @startup_screen_use_custom_logo = AppConfig::SETTINGS[:startup_screen_use_custom_logo]
    @sounds                      = true
    @spinner_enabled = true
    @alternate_rows_enabled     = true
    @table_dividers_enabled     = true
    @handwritten_enabled       = false
    @custom_theme_name          = nil
    @custom_theme_path          = nil
    @dynamic_theme_items        = {} # Stores running hex updates in memory

    # Load existing settings (or migrate the old config/settings.yml file).
    load
    # Create the user config file on first launch so the platform folder exists
    # even when the user exits without changing a setting.
    save unless File.exist?(AppConfig::CONFIG_FILE)
    notify_iterm2_handwritten_state
  end

  # Handwritten is a global display preference, independent of content language.
  # Keep the optional argument for compatibility with existing view call sites.
  def handwritten?(_lang_key = nil)
    !!@handwritten_enabled
  end

  def toggle_handwritten(_lang_key = nil)
    @handwritten_enabled = !@handwritten_enabled
    notify_iterm2_handwritten_state
  end

  # iTerm2's AutoLaunch helper watches this session variable and changes only
  # the ASCII Normal Font. Other terminals ignore this proprietary OSC.
  def notify_iterm2_handwritten_state
    return unless ENV['TERM_PROGRAM'] == 'iTerm.app'

    encoded_state = @handwritten_enabled ? 'MQ==' : 'MA=='
    $stdout.write("\e]1337;SetUserVar=slovokladHandwritten=#{encoded_state}\a")
    $stdout.flush
  rescue IOError, SystemCallError
    nil
  end

  def corrupt_on_load=(value)
    @corrupt_on_load = !!value
  end

  def selected_marker=(value)
    @selected_marker_symbol = value.to_s.gsub(/\A:/, '').to_sym
  end

  def selected_marker
    @selected_marker_symbol
  end

  def marker_symbol
    AppConfig::MARKERS.fetch(
      @selected_marker_symbol,
      AppConfig::MARKERS.fetch(AppConfig::SETTINGS[:marker_symbol])
    )
  end

  def corner_type
    @corner
  end

  def set_theme_item(item_key, truecolor_hex)
    @dynamic_theme_items ||= {}
    @dynamic_theme_items[item_key.to_sym] = truecolor_hex.to_s
  end

  def theme_items
    @dynamic_theme_items ||= {}
  end

  def theme_item(item_key)
    raw_theme = @theme || :default
    theme_sym = raw_theme.to_s.gsub(/\A:/, '').to_sym

    # Terminal en custom themes gebruiken dynamische kleuren
    custom_theme = !AppConfig::THEMES.key?(theme_sym)

    if theme_sym == :terminal || custom_theme
      dynamic_value = @dynamic_theme_items&.[](item_key.to_sym)
      return dynamic_value if dynamic_value && !dynamic_value.empty?
    end

    theme_table = AppThemes::THEME_DATA.fetch(theme_sym) do
      AppThemes::THEME_DATA[:default]
    end

    key = item_key.to_sym
    value = theme_table.fetch(key)

    if key == :selection_background && (value.nil? || value.to_s.strip.empty?)
      @selection_shade_resolver ||= TerminalThemeResolver.new
      return @selection_shade_resolver.shade_selection(
        theme_table.fetch(:background)
      )
    end

    value
  end

  def language_string(key = nil)
    return '' if key.nil?

    translations = AppTranslations::TRANSLATIONS.fetch(@language, {})
    translations.fetch(key.to_sym, '')
  end

  # Save all current instance variables to a YAML file
  def save
    FileUtils.mkdir_p(File.dirname(AppConfig::CONFIG_FILE))

    data = {
      selected_marker: @selected_marker_symbol,
      language: @language,
      theme: @theme,
      corner: @corner,
      sounds: @sounds,
      spinner_enabled: @spinner_enabled,
      alternate_rows_enabled: @alternate_rows_enabled,
      table_dividers_enabled: @table_dividers_enabled,
      mouse_focus_on_hover: @mouse_focus_on_hover,
      last_opened_filename: @last_opened_filename,
      last_selected_verb_table_id: @last_selected_verb_table_id,
      handwritten_enabled: @handwritten_enabled,
      startup_screen_font_name: @startup_screen_font_name,
      startup_screen_use_custom_logo: @startup_screen_use_custom_logo,
      # collapsing_borders: @collapsing_borders
      # study_strategy: @study_strategy
      custom_theme_name: @custom_theme_name,
      custom_theme_path: @custom_theme_path
    }

    config_path = AppConfig::CONFIG_FILE
    config_dir = File.dirname(config_path)
    yaml_data = YAML.dump(data)

    # Write beside the destination so the final rename stays on the same
    # filesystem. A private tempfile prevents partial writes and exposure
    # of settings while they are being serialized.
    Tempfile.create([".#{File.basename(config_path)}-", '.tmp'], config_dir) do |temp_file|
      temp_file.chmod(0o600)
      temp_file.write(yaml_data)
      temp_file.flush
      temp_file.fsync
      temp_file.close

      File.rename(temp_file.path, config_path)
    end

    # Best-effort directory sync makes the rename durable on platforms that
    # support opening and syncing directories.
    begin
      File.open(config_dir, File::RDONLY) { |directory| directory.fsync }
    rescue SystemCallError, IOError, NotImplementedError
      # Directory fsync is not available on every supported platform.
    end

    true
  rescue StandardError
    @corrupt_on_load = true
    false
  end

  # Load all settings from YAML-file (if the file exists)
  def load
    migrate_legacy_config unless File.exist?(AppConfig::CONFIG_FILE)
    return false unless File.exist?(AppConfig::CONFIG_FILE)

    raw_yaml = File.open(AppConfig::CONFIG_FILE, 'r:utf-8') do |file|
      raise ArgumentError, 'Settings file exceeds the maximum supported size of 1 MiB.' if file.stat.size > MAX_SETTINGS_FILE_SIZE

      content = file.read(MAX_SETTINGS_FILE_SIZE + 1)
      if content.bytesize > MAX_SETTINGS_FILE_SIZE
        raise ArgumentError, 'Settings file exceeds the maximum supported size of 1 MiB.'
      end

      content
    end
    return false if raw_yaml.strip.empty? # Empty file

    # Preserve the selected interface language when the rest of the YAML is corrupt.
    if (language_match = raw_yaml.match(/^\s*language:\s*:?(en|nl)\s*(?:#.*)?$/))
      recovered_language = language_match[1].to_sym
      @language = recovered_language if AppConfig::LANGUAGES.key?(recovered_language)
    end

    loaded_data = YAML.safe_load(
      raw_yaml,
      permitted_classes: [Symbol],
      aliases: true,
      symbolize_names: true
    )
    raise AppConfig.settings.language_string(:statusbar_yaml_hash_error) if loaded_data.nil? || !loaded_data.is_a?(Hash)

    @selected_marker_symbol = valid_setting(
      loaded_data[:selected_marker], # Let op: in save schrijf je hem weg als :selected_marker!
      AppConfig::MARKERS.keys,
      AppConfig::SETTINGS[:marker_symbol]
    )

    @language = valid_setting(
      loaded_data[:language],
      AppConfig::LANGUAGES,
      AppConfig::SETTINGS[:language]
    )

    saved_theme_val = loaded_data[:theme]

    saved_theme_sym = saved_theme_val.to_s.gsub(/\A:/, '').to_sym unless saved_theme_val.nil?
    ingebouwde_themas = %i[default bw cga crt amber borland ttx c64 tos terminal]

    @theme = if saved_theme_sym && !ingebouwde_themas.include?(saved_theme_sym)
               saved_theme_sym # Retain the custom theme symbol cleanly
             else
               valid_setting(saved_theme_val, AppConfig::THEMES, AppConfig::SETTINGS[:theme])
             end

    @corner = valid_setting(
      loaded_data[:corner],
      AppConfig::CORNERS,
      AppConfig::SETTINGS[:corner]
    )

    @sounds = valid_boolean((loaded_data.key?(:sounds) ? loaded_data[:sounds] : loaded_data[:beeps]), true)
    @spinner_enabled = valid_boolean(loaded_data.key?(:spinner_enabled) ? loaded_data[:spinner_enabled] : loaded_data[:rotation_indicator_enabled], true)
    @alternate_rows_enabled = valid_boolean(loaded_data[:alternate_rows_enabled], true)
    @table_dividers_enabled = valid_boolean(loaded_data[:table_dividers_enabled], true)
    @mouse_focus_on_hover = valid_boolean(loaded_data[:mouse_focus_on_hover], AppConfig::SETTINGS[:mouse_focus_on_hover])
    @handwritten_enabled = valid_boolean(loaded_data[:handwritten_enabled], false)
    @last_opened_filename = loaded_data[:last_opened_filename] || AppConfig::SETTINGS[:last_opened_filename]
    saved_verb_table_id = loaded_data[:last_selected_verb_table_id]
    @last_selected_verb_table_id = saved_verb_table_id if saved_verb_table_id.nil? || saved_verb_table_id.is_a?(String)
    @startup_screen_font_name = loaded_data[:startup_screen_font_name] || AppConfig::SETTINGS[:startup_screen_font_name]
    @startup_screen_use_custom_logo = valid_boolean(
      loaded_data[:startup_screen_use_custom_logo],
      AppConfig::SETTINGS[:startup_screen_use_custom_logo]
    )
    @custom_theme_name = loaded_data[:custom_theme_name]
    @custom_theme_path = loaded_data[:custom_theme_path]

    # @collapsing_borders = valid_boolean(loaded_data[:collapsing_borders], AppConfig::SETTINGS[:collapsing_borders])

    # @study_strategy = loaded_data[:study_strategy] || AppConfig::SETTINGS[:study_strategy]

    true
  rescue StandardError
    @corrupt_on_load = true
    false
  end

  def migrate_legacy_config
    legacy_file = AppConfig::LEGACY_CONFIG_FILE
    return unless File.file?(legacy_file)

    FileUtils.mkdir_p(File.dirname(AppConfig::CONFIG_FILE))
    FileUtils.cp(legacy_file, AppConfig::CONFIG_FILE)
  end

  private

  def valid_setting(value, allowed_values, default)
    return default if value.nil?

    value = value.to_s.gsub(/\A:/, '').to_sym

    # If a complete AppConfig hash is provided, extract its keys.
    valid_keys = allowed_values.is_a?(Hash) ? allowed_values.keys : allowed_values

    if valid_keys.include?(value)
      value
    else
      default
    end
  end

  def valid_boolean(value, default)
    return value if [true, false].include?(value)

    default
  end
end
