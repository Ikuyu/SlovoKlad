# frozen_string_literal: true

require 'minitest/autorun'
require 'minitest/mock'
require 'stringio'
require 'tmpdir'

# The CLI parser and confirmation prompt do not need the native terminal layer.
$LOADED_FEATURES << 'ffi'
$LOADED_FEATURES << 'ffi.rb'
$LOADED_FEATURES << File.expand_path('../lib/ratin_field.rb', __dir__)
require_relative '../config/cli_handler'
require_relative '../models/provider_credentials_store'
require_relative '../models/google_translate_verb_meaning_lookup'

class CliVerbTableImportTest < Minitest::Test
  def with_confirmation_input(input)
    original_stdin = $stdin
    original_stdout = $stdout
    $stdin = StringIO.new(input)
    $stdout = StringIO.new
    result = yield
    [result, $stdout.string]
  ensure
    $stdin = original_stdin
    $stdout = original_stdout
  end

  def test_saves_unconfirmed_translation_details_without_printing_a_long_list
    Dir.mktmpdir('slovoklad-diagnostics') do |directory|
      path = File.join(directory, 'unconfirmed.json')
      entries = [{
        source_language: 'en',
        source_form: 'went',
        target_language: 'nl',
        translation_candidate: 'ging',
        reason: 'Candidate not confirmed.'
      }]

      saved_path = CliHandler.send(
        :save_unconfirmed_verb_meaning_diagnostics,
        entries,
        path: path
      )

      assert_equal path, saved_path
      report = JSON.parse(File.read(path))
      assert_equal 'went', report.first['source_form']
      assert_equal 'ging', report.first['translation_candidate']
    end
  end

  def test_cli_option_selects_the_replacement_import_action
    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    parser.parse!(['--import-verb-tables'])

    assert_equal true, options[:import_verb_tables]
    assert CliHandler.send(:data_action_requested?, options)
  end



  def test_list_verb_tables_option_is_a_standalone_data_action
    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    parser.parse!(['--list-verb-tables'])

    assert_equal true, options[:list_verb_tables]
    assert CliHandler.send(:data_action_requested?, options)
    assert_silent do
      CliHandler.send(:validate_data_action_target!, true, '', options)
    end
  end

  def test_list_verb_tables_prints_supported_codes_and_language_names
    original_stdout = $stdout
    output = StringIO.new
    $stdout = output

    CliHandler.send(:print_available_verb_table_datasets)

    assert_includes output.string, '  ▪ en (English)'
    assert_includes output.string, '  ▪ de (Deutsch)'
    assert_includes output.string, '  ▪ he (עברית)'
  ensure
    $stdout = original_stdout
  end

  def test_import_verb_table_language_defaults_to_english_and_can_be_selected
    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    parser.parse!(['--import-verb-tables'])

    assert_equal 'en', options[:verb_table_language]

    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    parser.parse!(['--language', 'DE', '--import-verb-tables'])

    assert_equal 'de', options[:verb_table_language]
    assert_equal true, options[:import_verb_tables]
  end


  def test_cli_can_select_cygnet_translation_route
    route, = with_confirmation_input("1\n") do
      CliHandler.send(:prompt_verb_meaning_route)
    end
    assert_equal 'cygnet', route
  end

  def test_cli_can_select_google_translation_route
    route, = with_confirmation_input("2\n") do
      CliHandler.send(:prompt_verb_meaning_route)
    end
    assert_equal 'google', route
  end

  def test_cli_can_choose_to_fill_only_empty_meanings
    mode, = with_confirmation_input("1\n") do
      CliHandler.send(:prompt_verb_meaning_fill_mode)
    end
    assert_equal :fill_missing, mode
  end

  def test_cli_can_choose_to_replace_all_meanings_without_confirming_at_mode_selection
    mode, output = with_confirmation_input("2\n") do
      CliHandler.send(:prompt_verb_meaning_fill_mode)
    end
    assert_equal :replace, mode
    refute_includes output, 'including manual entries'
  end

  def test_cli_fill_mode_cancels_when_input_is_closed
    mode, = with_confirmation_input('') do
      CliHandler.send(:prompt_verb_meaning_fill_mode)
    end
    assert_nil mode
  end

  def test_fill_verb_meanings_option_selects_online_lookup_action
    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    parser.parse!(['--fill-verb-meanings', 'nl'])

    assert_equal 'nl', options[:fill_verb_meanings]
    assert CliHandler.send(:data_action_requested?, options)
  end


  def test_configure_services_is_a_standalone_data_action
    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    parser.parse!(['--configure-services'])

    assert_equal true, options[:configure_services]
    assert CliHandler.send(:data_action_requested?, options)
    assert_silent { CliHandler.send(:validate_data_action_target!, true, '', options) }
  end

  def test_generate_context_option_is_an_ai_data_action
    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    parser.parse!(['--generate-context'])

    assert_equal true, options[:generate_context]
    assert CliHandler.send(:data_action_requested?, options)
    help_text = parser.to_s.gsub(/\s+/, ' ')
    assert_includes help_text, 'Use AI to generate 3–10 word example contexts'

    legacy_options = CliHandler.send(:default_options)
    legacy_parser = CliHandler.send(:build_option_parser, legacy_options)
    assert_raises(OptionParser::InvalidOption) { legacy_parser.parse!(['--generate-contexts']) }
  end

  def test_google_translate_configuration_defaults_to_the_public_endpoint
    config, output = with_confirmation_input("\n\n") do
      CliHandler.send(:prompt_google_translate_configuration)
    end

    assert_equal 'endpoint', config['mode']
    assert_equal GoogleTranslateVerbMeaningLookup::BATCH_ENDPOINT, config['endpoint']
    assert_includes output, 'Google Translate-compatible endpoint'
  end

  def test_google_translate_configuration_accepts_a_cloud_api_key
    config, output = with_confirmation_input("1\ncloud-api-key\n") do
      CliHandler.send(:prompt_google_translate_configuration)
    end

    assert_equal 'cloud_api', config['mode']
    assert_equal 'cloud-api-key', config['api_key']
    assert_includes output, 'billing enabled'
  end

  def test_google_translate_configuration_can_change_the_endpoint
    config, = with_confirmation_input("3\nhttps://translate.example.test/batch\n") do
      CliHandler.send(:prompt_google_translate_configuration)
    end

    assert_equal 'https://translate.example.test/batch', config['endpoint']
  end

  def test_provider_credentials_are_saved_per_service_with_private_file_permissions
    Dir.mktmpdir('slovoklad-credentials') do |directory|
      store = ProviderCredentialsStore.new(directory: directory)
      store.write('cloudflare', account_id: 'account-123', api_token: 'secret-token')
      store.write('google_cloud', project_id: 'project-456', api_key: 'google-secret')

      assert_equal({ 'account_id' => 'account-123', 'api_token' => 'secret-token' }, store.read('cloudflare'))
      assert_equal({ 'project_id' => 'project-456', 'api_key' => 'google-secret' }, store.read('google_cloud'))
      unless RUBY_PLATFORM.match?(/mswin|mingw|cygwin/i)
        assert_equal 0o600, File.stat(File.join(directory, ProviderCredentialsStore::FILE_NAME)).mode & 0o777
      end
    end
  end

  def test_reset_verb_tables_option_selects_reset_action
    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    parser.parse!(['--reset-verb-tables'])

    assert_equal true, options[:reset_verb_tables]
    assert CliHandler.send(:data_action_requested?, options)
  end

  def test_reset_action_removes_only_verb_tables_and_saves_library
    table = Object.new
    db = Struct.new(:verb_tables, :selected_verb_table_id, :subjects, :saved) do
      def save(_path)
        self.saved = true
      end
    end.new([table], 'selected-table', [:ordinary_vocabulary], false)

    with_confirmation_input("y\n") do
      CliHandler.send(:execute_verb_table_reset_action, db, 'library.json')
    end

    assert_empty db.verb_tables
    assert_nil db.selected_verb_table_id
    assert_equal [:ordinary_vocabulary], db.subjects
    assert_equal true, db.saved
  end

  def test_cancelled_reset_leaves_library_unchanged
    table = Object.new
    db = Struct.new(:verb_tables, :selected_verb_table_id, :subjects, :saved) do
      def save(_path)
        self.saved = true
      end
    end.new([table], 'selected-table', [:ordinary_vocabulary], false)

    with_confirmation_input("n\n") do
      CliHandler.send(:execute_verb_table_reset_action, db, 'library.json')
    end

    assert_equal [table], db.verb_tables
    assert_equal 'selected-table', db.selected_verb_table_id
    assert_equal false, db.saved
  end

  def test_reset_confirmation_defaults_to_yes
    result, output = with_confirmation_input("\n") do
      CliHandler.send(:confirm_verb_table_reset)
    end

    assert_equal true, result
    assert_includes output, '[Y/n]'
  end

  def test_reset_confirmation_accepts_explicit_yes
    result, = with_confirmation_input("y\n") do
      CliHandler.send(:confirm_verb_table_reset)
    end

    assert_equal true, result
  end

  def test_file_argument_can_precede_or_follow_options
    [
      ['library.json', '--import-verb-tables'],
      ['--import-verb-tables', 'library.json']
    ].each do |arguments|
      options = CliHandler.send(:default_options)
      parser = CliHandler.send(:build_option_parser, options)
      remaining = arguments.dup
      parser.parse!(remaining)

      assert_equal true, options[:import_verb_tables]
      assert_equal ['library.json'], remaining
    end
  end

  def test_confirmation_defaults_to_yes
    result, output = with_confirmation_input("\n") do
      CliHandler.send(:confirm_verb_table_replacement)
    end

    assert_equal true, result
    assert_includes output, '[Y/n]'
  end

  def test_confirmation_accepts_explicit_yes
    result, = with_confirmation_input("Y\n") do
      CliHandler.send(:confirm_verb_table_replacement)
    end

    assert_equal true, result
  end

  def test_confirmation_accepts_no
    result, = with_confirmation_input("n\n") do
      CliHandler.send(:confirm_verb_table_replacement)
    end

    assert_equal false, result
  end

  def test_invalid_confirmation_repeats_prompt
    result, output = with_confirmation_input("maybe\nN\n") do
      CliHandler.send(:confirm_verb_table_replacement)
    end

    assert_equal false, result
    assert_equal 2, output.split('[Y/n]', -1).length - 1
  end

  def test_end_of_input_cancels
    result, = with_confirmation_input('') do
      CliHandler.send(:confirm_verb_table_replacement)
    end

    assert_equal false, result
  end
  def test_fill_and_import_to_deck_option_captures_index_file_and_target_language
    options = CliHandler.send(:default_options)
    parser = CliHandler.send(:build_option_parser, options)
    remaining = ['--fill-and-import', '3', 'terms.txt', '--language', 'nl', 'library.json']
    parser.parse!(remaining)

    assert_equal '3', options[:fill_and_import_to_deck]
    assert_equal 'nl', options[:verb_table_language]
    assert_equal true, options[:verb_table_language_set]
    assert CliHandler.send(:data_action_requested?, options)
    assert_equal ['terms.txt', 'library.json'], remaining
  end

  def test_fill_and_import_skips_all_existing_cards_without_modifying_empty_meanings
    Dir.mktmpdir('slovoklad-existing-terms') do |directory|
      terms_path = File.join(directory, 'terms.txt')
      terms = %w[one two three four five]
      File.write(terms_path, terms.join("\n"), encoding: 'UTF-8')
      existing_cards = terms.map { |term| Struct.new(:term, :meaning).new(term, term == 'one' ? '' : "meaning of #{term}") }
      deck = Struct.new(:cards).new(existing_cards)
      db = Object.new
      save_called = false
      db.define_singleton_method(:save) { |_path| save_called = true }

      original_stdout = $stdout
      output = StringIO.new
      $stdout = output
      begin
        CliHandler.stub(:resolve_import_target_deck, deck) do
          CliHandler.send(:execute_fill_and_import_to_deck_action, db, 'library.json', '1', terms_path, 'nl')
        end
      ensure
        $stdout = original_stdout
      end

      assert_equal 5, deck.cards.length
      assert_equal '', deck.cards.first.meaning
      refute save_called
      assert_includes output.string, 'Terms already in Deck: 5'
      assert_includes output.string, 'New cards created with meanings: 0'
    end
  end

  def test_fill_and_import_to_deck_rejects_fewer_than_five_terms_before_lookup
    Dir.mktmpdir('slovoklad-terms') do |directory|
      terms_path = File.join(directory, 'terms.txt')
      File.write(terms_path, "one\ntwo\nthree\nfour\n", encoding: 'UTF-8')
      original_stderr = $stderr
      output = StringIO.new
      $stderr = output

      begin
        error = assert_raises(SystemExit) do
          CliHandler.send(
            :execute_fill_and_import_to_deck_action,
            Object.new,
            'library.json',
            '1',
            terms_path,
            'nl'
          )
        end

        assert_equal 1, error.status
        assert_includes output.string, 'At least 5 terms are required'
      ensure
        $stderr = original_stderr
      end
    end
  end

end
