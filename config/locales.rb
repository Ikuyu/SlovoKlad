module AppTranslations
  TRANSLATIONS = {
    en: {
      # {} will be use to collapse/expand tree items
      menu_app_name: '%<app_name>s',
      menu_help: 'Help',
      sub_menu_about: 'About',
      sub_menu_credentials: 'Credentials',
      sub_menu_update: 'Update',
      sub_menu_quit: 'Quit',
      sub_menu_visit_website: 'Visit website',
      sub_menu_compose_support_email: 'Compose support email',
      menu_title: 'Menu F10',
      about_title: 'About',
      table_title: 'Deck ]',
      verb_table_title: 'Verbs',
      verb_table_new: 'New verb table',
      verb_table_language_placeholder: 'Language code: en, de or ru',
      verb_table_name_placeholder: 'Table name',
      verb_table_language_error: 'Choose en, de or ru and enter a table name.',
      custom_verb_table_new_title: 'New table',
      custom_verb_table_edit_title: 'Edit table',
      custom_verb_table_language_placeholder: 'Language code (e.g. en)',
      custom_verb_table_columns_placeholder: 'Columns, separated by commas',
      custom_verb_table_delete_placeholder: 'Type DELETE here to remove this table',
      custom_verb_table_delete_confirm_title: 'Confirm deletion',
      custom_verb_table_delete_confirm_message: 'Are you sure you want to delete this verb table?',
      custom_verb_table_deleted_message: 'Verb table deleted.',
      custom_verb_table_required_error: 'Enter a language code and at least one column.',
      custom_verb_table_standard_language_error: 'This language code is already used by a standard verb table.',
      custom_verb_table_duplicate_language_error: 'This language code is already used by another verb table.',
      custom_verb_table_edit_only_error: 'Only custom verb tables can be edited.',
      tree_title: 'Library [',
      print_header: 'Deck',
      drag_and_drop_sources: 'sources',
      drag_and_drop_decks: 'decks',
      drag_and_drop_cards: 'cards',
      statusbar_speech_command_not_configured: 'Speech not configured (use --speech-command and --speech-voice)',
      statusbar_update_available: 'New version available: %{version}',
      statusbar_update_checking: 'Checking for updates…',
      statusbar_update_installing: 'Installing update…',
      statusbar_update_none: 'SlovoKlad is up to date.',
      statusbar_update_confirm: 'Version %{version} is available. Update now? (y/n)',
      statusbar_update_cancelled: 'Update cancelled.',
      statusbar_update_error: 'Update failed: %{error}',
      statusbar_update_local_changes: 'Updating not possible: program files have been modified.',
      statusbar_update_not_configured: 'Executable updates are not configured yet.',
      statusbar_speech_command_missing_placeholders: 'Speech command template must include {text} and {voice}',
      statusbar_speech_text_too_long: 'Text is too long for speech synthesis (maximum 10,000 characters)',
      statusbar_speech_command_not_found: 'Speech command not found',
      statusbar_speech_command_invalid: 'Invalid speech command template',
      statusbar_speech_engine_loading: 'Loading speech engine; the first use may take a moment',
      statusbar_speech_language_not_supported: 'Silero supports Russian only!',
      statusbar_no_change: 'No change',
      statusbar_already_set: 'already set',
      statusbar_one_node_deleted: '1 node deleted.',
      statusbar_multiple_nodes_deleted: '%{count} nodes deleted.',
      statusbar_add_nodes_can_only_be_used_in_library: 'Can only add tree nodes in the library',
      statubasr_delete_nodes_can_only_be_used_in_library: 'Can only delete tree nodes in the library',
      statusbar_rename_nodes_can_only_be_used_in_library: 'Can only rename tree nodes in the library',
      statusbar_add_can_only_be_used_in_decks: 'Can only add cards in a deck',
      statusbar_edit_can_only_be_used_in_decks: 'Can only edit cards in a deck',
      statusbar_delete_can_only_be_used_in_decks: 'Can only delete cards in a deck',
      statusbar_one_card_deleted: '1 card deleted.',
      statusbar_one_verb_entry_deleted: '1 verb entry deleted.',
      statusbar_multiple_cards_deleted: '%{count} cards deleted.',
      statusbar_multiple_verb_entries_deleted: '%{count} verb entries deleted.',
      statusbar_remove_duplicates_from: 'Remove all duplicates from',
      statusbar_x_duplicates_removed: 'duplicate cards removed',
      statusbar_no_duplicates_found_in: 'No duplicate cards found in',
      statusbar_no_duplicates_found_in_selection: 'No duplicate cards in the selection',
      statusbar_duplicates_removed_from: 'duplicate cards successfully removed from',
      statusbar_nothing_to_reset_in: 'Nothing to reset in',
      statusbar_selected_items: 'selected items',
      statusbar_reset_success: 'cards successfully reset in',
      statusbar_reset_all_in: 'Reset all decks in',
      statusbar_contains_sub_decks: 'contains sub-decks (add ! to override)',
      statusbar_title: 'Command :',
      statusbar_new_no_write_last_change: 'No write since last change (add ! to override)',
      statusbar_saved: 'Saved',
      statusbar_new_file: '[New]',
      statusbar_written: 'Written',
      statusbar_opened: 'File loaded successfully',
      statusbar_lines_unit: 'lines',
      statusbar_bytes_unit: 'bytes',
      statusbar_imported: 'Successfully imported',
      statusbar_imported_into: 'cards into',
      statusbar_argument_required: 'Argument required',
      statusbar_saveas_argument_required: ':saveas <filename>',
      statusbar_open_argument_required: ':open <filename>',
      statusbar_theme_argument_required: ':theme <filename>',
      statusbar_import_argument_required: ':import <filename>',
      statusbar_file_not_found: 'File not found',
      statusbar_theme_not_found: 'Theme not found',
      statusbar_theme_hash_error: 'Theme must return a valid key-value Hash',
      statusbar_yaml_hash_error: 'YAML data is not a valid Hash structure',
      statusbar_file_removed_or_deleted: 'File has been moved or deleted',
      statusbar_theme_error: 'Invalid theme structure',
      statusbar_theme_syntax_error: 'Syntax error(s) found',
      statusbar_no_filename_known: 'No filename known',
      statusbar_save_not_dirty: 'No changes',
      statusbar_unexpected_extension: 'Unexpected extension (add ! to override)',
      statusbar_already_exists: 'File exists (add ! to override)',
      statusbar_quit_warning: 'Unsaved changes — type :q! in the command line to quit anyway!',
      statusbar_save_error: 'Error',
      statusbar_write_error: 'Error',
      statusbar_write_blocked_unreadable: 'Saving blocked: the current library could not be loaded; use w! only if you intend to overwrite it',
      statusbar_open_error: 'Error',
      statusbar_empty_file_error: 'Empty data file (0 bytes)',
      statusbar_import_error: 'Error',
      statusbar_print_error: 'Error',
      statusbar_not_a_source_or_deck: 'no source or deck selected',
      statusbar_no_deck_selected: 'No deck selected',
      statusbar_dir_not_exists: 'directory does not exist',
      statusbar_import_no_valid_csv: 'The CSV file is invalid or not in order',
      statusbar_include_header: 'Include header? (y/n)',
      statusbar_export_success: 'Packed',
      statusbar_template_file_error: 'Failed to generate print template',
      statusbar_printed_from: 'cards from',
      statusbar_exported_decks: 'decks',
      statusbar_exported_cards: 'cards',
      statusbar_exported_into: 'into',
      statusbar_export_error: 'Error',
      statusbar_choose_format: 'Choose format',
      statusbar_format: '<1> CSV or <2> XML',
      statusbar_deck_not_empty: 'The deck already contains cards. Append anyway? (y/n)',
      statusbar_table_error: 'Error',
      statusbar_deck_empty: 'Empty deck',
      statusbar_save_confirmation: 'Save anyway? (y/n)',
      statusbar_sounds_on: 'Sounds: on',
      statusbar_sounds_off: 'Sounds: off',
      statusbar_spinner_on: 'Spinner: on',
      statusbar_spinner_off: 'Spinner: off',
      statusbar_hover_focus_on: 'Hover focus: on',
      statusbar_hover_focus_off: 'Hover focus: off',
      statusbar_replace_with: 'Replace with',
      statusbar_unknown_command: 'Unknown command',
      statusbar_show_active_corner: 'Active corner style',
      statusbar_show_active_theme: 'Active theme',
      statusbar_show_active_lang: 'Active language',
      statusbar_show_active_marker: 'Active marker',
      statusbar_corner_not_available: 'Corner not available',
      statusbar_theme_not_available: 'Theme not available',
      statusbar_lang_not_available: 'Language not available',
      statusbar_marker_not_available: 'Marker not available',
      statusbar_corners: 'Corners',
      statusbar_available_corners: 'plain, rounded',
      statusbar_languages: 'Languages',
      statusbar_available_languages: 'en, nl',
      statusbar_themes: 'Themes',
      statusbar_available_themes: 'default, bw, cga, crt, amber, borland, teletext, c64, tos, terminal',
      statusbar_markers: 'Markers',
      statusbar_available_markers: 'cross, block, plus, asterisk',
      statusbar_corner_succes: 'Corner successfully set to',
      statusbar_theme_succes: 'Theme successfully set to',
      statusbar_lang_succes: 'Language successfully set to English',
      statusbar_marker_succes: 'Marker successfully set to',
      statusbar_no_cards_available: 'No cards available',
      statusbar_not_enough_cards_selected: 'Not enough cards marked',
      statusbar_two_of_a_kind_min_cards: 'Select at least 4 cards first',
      statusbar_multiple_choice_min_cards: 'Select at least 4 cards first',
      statusbar_two_of_a_kind_start_failed: 'Two of a Kind could not be started. Please check that enough cards are available.',
      table_header_field1: 'Study',
      table_header_field2: 'Term',
      table_header_field3: 'Context',
      table_header_field4: 'Meaning',
      verb_all_fields_required: 'All fields are required',
      table_title_add_card: 'Deck: add',
      table_title_edit_card: 'Deck: edit',
      statusbar_modification_eror: 'Error',
      statusbar_term_meaning_required: 'Term and meaning are required',
      statusbar_query_required: 'Query is required',
      statusbar_name_required: 'Name is required',
      table_placeholder_term: 'Term',
      table_placeholder_context: 'Context',
      table_placeholder_meaning: 'Meaning',
      tree_title_rename: 'Library: rename',
      tree_context_undo: 'Undo',
      tree_context_redo: 'Redo',
      tree_context_add: 'Add',
      tree_context_rename: 'Rename',
      tree_context_delete: 'Delete',
      context_reset: 'Reset',
      context_dedup: 'Dedup',
      tree_context_collapse: 'Collapse',
      tree_context_expand: 'Expand',
      tree_context_study: 'Study',
      tree_context_search: 'Search',
      tree_context_replace: 'Replace',
      tree_context_generate_contexts: 'Generate contexts',
      table_context_undo: 'Undo',
      table_context_redo: 'Redo',
      table_context_add: 'Add',
      table_context_rename: 'Edit',
      table_context_delete: 'Delete',
      table_context_sort: 'Sort',
      table_context_search: 'Search',
      table_context_replace: 'Replace',
      table_context_speak: 'Speak',
      table_context_study: 'Study',
      table_context_generate_contexts: 'Generate contexts',
      table_context_fill_meanings: 'Fill meanings',
      context_generation_language_title: 'Language',
      context_generation_language_placeholder: 'Language code (e.g. nl)',
      verb_meaning_route_title: 'Fill meanings — translation route',
      verb_meaning_route_placeholder: '<1> Cygnet (local) <2> Google Translate (online).',
      verb_meaning_route_invalid: 'Invalid choice.',
      verb_meaning_fill_mode_title: 'Fill meanings — choose an action',
      verb_meaning_fill_mode_placeholder: 'Choose action: <1> Fill empty fields only <2> Replace all.',
      verb_meaning_fill_mode_invalid: 'Invalid choice.',
      cygnet_download_title: 'Download Cygnet database?',
      cygnet_download_placeholder: 'Download Cygnet (about 90 MB)? (y/n)',
      cygnet_download_invalid: 'Invalid choice.',
      cygnet_download_declined: 'Cygnet download declined. Restart Fill meanings and choose <2> Google Translate.',
      verb_meaning_replace_confirm: 'Replace all existing meanings, including manual entries? (y/n)',
      statusbar_context_generation_invalid_language: 'Enter a supported ISO 639-1 language code (e.g. nl).',
      cloudflare_credentials_title: 'Credentials',
      cloudflare_worker_tooltip: 'A Cloudflare Worker is required to generate contexts with AI.',
      statusbar_cloudflare_credentials_saved: 'Cloudflare AI credentials saved.',
      statusbar_context_generation_started: 'Generating contexts in the background…',
      statusbar_context_generation_running: 'Context generation is already running.',
      statusbar_context_generation_completed: 'Context generation finished: %{generated} added, %{failed} failed, %{language_undetermined} languages undetermined.',
      statusbar_context_generation_failed: 'Context generation failed',
      statusbar_nothing_to_do: 'Nothing to do.',
      statusbar_fill_meanings_requires_verb_table: 'This command only works when the verb table is visible.',
      statusbar_verb_meaning_fill_started: 'Updating verb meanings in the background…',
      statusbar_verb_meaning_fill_completed_cygnet: 'Verb meanings updated: %{filled} updated, %{failed} no verb-to-verb match found.',
      statusbar_verb_meaning_fill_completed_google: 'Verb meanings updated: %{filled} updated, %{failed} not confirmed.',
      statusbar_verb_meaning_fill_failed: 'Filling verb meanings failed',
      statusbar_verb_meaning_language_undetermined: 'Could not determine the language of the existing meanings. Add at least five meanings or try again.',
      form_context_cut: 'Cut',
      form_context_copy: 'Copy',
      form_context_paste: 'Paste',
      study_session_exit: 'Exit',
      statusbar_form_error: 'Error',
      statusbar_no_name_specified: 'no name specified',
      hint: '⇥ Tab: Cycle Fields, ↵ Enter: OK, Esc: Cancel',
      statusbar_search_error: 'Error',
      statusbar_replace_error: 'Error',
      statusbar_invalid_regex: 'Invalid regular expression',
      search_title_verbs: 'Verbs: search',
      search_and_replace_title_verbs: 'Verbs: find and replace',
      search_title_table: 'Deck: search',
      search_title_tree: 'Library: search',
      search_and_replace_title_table: 'Deck: find and replace',
      search_and_replace_title_tree: 'Library: find and replace',
      search_placeholder: 'Search…',
      replace_placeholder: 'Replace with…',
      search_case_sensitive: 'Case-sensitive',
      search_regex: 'Regex',
      search_all: 'All',
      search_ignore_accents: 'Ignore accents',
      statusbar_no_query_specified: 'no query specified',
      statusbar_no_results_found: 'no results found',
      statusbar_search_term_not_found: 'No matches for',
      statusbar_replace_term_not_found: 'Nothing to replace for',
      alert_title: 'Alert',
      alert_library_not_loaded: 'Library not loaded',
      alert_library_file_not_found: 'File not found',
      alert_library_missing_new: 'A new empty library will be used. It will be created when you save.',
      alert_library_file_unreadable: 'File could not be read',
      alert_config_err_msg: "Failed to load settings.\n\nRunning app with default values",
      alert_cancel_ok: 'Press <Enter> to confirm or <Esc> to cancel',
      alert_ok: 'Press <Enter> to continue',
      statusbar_study_session_error: 'Error',
      statusbar_deck_study_unavailable: 'Deck study commands are not available in the Verbs workspace.',
      statusbar_verb_study_unavailable: 'Verb study commands are not available in the Deck workspace.',
      statusbar_study_memory_limit_reached: 'The maximum number of cards allowed in the Memory game is',
      study_two_of_a_kind_title_give_card: 'ENTER = GIVE CARD',
      study_two_of_a_kind_title_no_card: "TAB = I DON'T HAVE IT",
      study_two_of_a_kind_title_wait: 'WAIT…',
      study_two_of_a_kind_title_start: 'ENTER = START',
      study_two_of_a_kind_title_ask_again: 'ENTER = ASK AGAIN',
      study_two_of_a_kind_title_ask: 'ENTER = ASK',
      study_two_of_a_kind_title_you_have_it: 'YOU HAVE IT!',
      statusbar_study_two_of_a_kind_warning: 'You have the card—hand it over',
      statusbar_study_two_of_a_kind_user: 'User',
      statusbar_study_two_of_a_kind_computer: 'Computer',
      study_status_screen_drill: 'CARDS DRILL',
      study_status_screen_verb_drill: 'VERBS DRILL',
      study_status_screen_spot_differences: 'SPOT THE DIFFERENCES',
      study_status_screen_quiz: 'QUIZ',
      study_status_screen_multiple_choice: 'MULTIPLE CHOICE',
      study_status_screen_play_memory: 'MEMORY GAME',
      study_status_screen_play_two_of_a_kind: 'TWO OF A KIND GAME',
      study_status_screen_flashcards: 'FLASHCARDS',
      study_status_screen_verbs: 'VERBS',
      study_status_screen_start: 'Select a level <1–3>',
      study_status_screen_finished: 'Press any key to continue',
      study_status_screen_passed: 'Well done',
      study_status_screen_exercise_completed: 'Exercise completed',
      study_status_screen_memory_game_completed: 'All pairs found',
      study_status_screen_failed: 'Try again later',
      study_multiple_choice_right: 'Right',
      study_multiple_choice_wrong: 'Wrong',
      study_modus_front: 'FRT',
      study_modus_back: 'BCK',
      study_modus_alternate: 'ALT',
      study_modus_mixed: 'MIX',
      study_quiz_front: 'Front',
      study_quiz_back: 'Back',
      study_question: 'Q:',
      study_answer: 'A:',
      study_context: 'Context: ',
      study_context_not_available: 'n/a',
      study_drill_title: 'Cards drill',
      study_verb_drill_title: 'Verbs drill',
      study_spot_differences_title: 'Spot the Differences',
      study_spot_differences_instruction: 'TAB = EXCLUDE · ENTER = CHOOSE',
      study_spot_differences_first_choice: 'TAB = EXCLUDE · 1ST CHOICE',
      study_spot_differences_second_choice: 'TAB = EXCLUDE · 2ND CHOICE',
      study_spot_differences_right: 'RIGHT',
      study_spot_differences_wrong: 'WRONG',
      spot_differences_need_two_verbs: 'Select at least two Study verbs with populated forms',
      spot_differences_need_two_columns: 'This exercise requires at least two conjugation columns',
      verb_drill_choose_direction: 'Choose recall prompt: 1 = Infinitive · 2 = Meaning',
      verb_drill_no_table: 'No verb table is selected',
      verb_drill_select_rows: 'Mark one or more verbs first.',
      cards_drill_select_rows: 'Mark one or more cards first',
      study_drill_title_instruction: 'TAB = EXCLUDE · ENTER = REVEAL',
      study_quiz_title: 'Quiz',
      study_quiz_title_instruction: 'TAB = EXCLUDE · ENTER = ANSWER',
      study_multiple_choice_title_instruction: 'TAB = EXCLUDE · 1–4 = CHOOSE',
      study_quiz_title_answer: 'ANSWER · WAIT…',
      study_multiple_choice_title: 'Multiple Choice',
      study_play_memory_title: 'Play Memory',
      study_memory_title_turn_card: 'TURN OVER A CARD',
      study_memory_title_turn_next: 'TURN OVER THE NEXT CARD',
      study_memory_title_pair: 'IT\'S A PAIR',
      study_memory_title_not_pair: 'NOT A PAIR',
      study_play_two_of_a_kind_title: 'Play Two of a Kind',
      statusbar_difficulty: 'Difficulty',
      statusbar_levels: '<1> Easy <2> Medium <3> Hard',
      statusbar_good_luck: 'Good luck',
      statusbar_test_about_to_begin: 'The test is about to begin',
      statusbar_min_req_cards: 'Select a deck with at least four cards',
      study_test_passed: 'Test passed',
      study_test_failed: 'Test failed',
      study_test_completed_on_time: 'completed on time',
      study_test_time_up: 'time is up',
      help_main_title: 'Help',
      help_startup_screen_title: 'Help (2): startup screen',
      help_main_screen_title: 'Help (3): main screen',
      help_commands_title: 'Help (4): commands',
      help_library_title: 'Help (5): library',
      help_deck_title: 'Help (6): deck',
      help_verbs_title: 'Help (7): verbs',
      help_study_title: 'Help (8): study',
      help_input_fields_title: 'Help (9): input fields',
      mail_subject: '%<app_name>s support request',
      about_message: <<~TEXT,
        %<app_name>s

        An interactive TUI dashboard and language-learning aid

        Version %<app_version>s

        Built with Ruby %<ruby_version>s
        Powered by Ratatui Ruby %<ratatui_ruby_version>s

        Copyright (c) %<app_copyright_year>s Edwin H. Jonkvorst.
        All rights reserved.
      TEXT
      help_main: <<~TEXT,
        1 : This help menu
        2 : Startup screen
        3 : Main screen
        4 : Commands
        5 : Library
        6 : Deck
        7 : Verbs
        8 : Study
        9 : Input fields
      TEXT
      help_startup_screen: <<~TEXT,
        F       : Next font
        Shift+F : Previous font
        R       : Show logo
        T       : Next theme
        Shift+T : Previous theme
      TEXT
      help_main_screen: <<~TEXT,
        ?       : Help
        :       : Menu
        [       : Library
        ]       : Deck
        Tab     : Next panel
        Backtab : Previous panel
        >       : Open verb table
        <       : Return to library/deck
        Shift+A : Toggle alternate rows colors
        C       : Toggle corner style (round/plain)
        Shift+H : Toggle focus follows mouse
        I       : Toggle spinner
        S       : Cycle marker symbol
        T       : Next theme
        Shift+T : Previous theme
        |       : Toggle vertical dividers
        F3      : Toggle handwritten lettering
      TEXT
      help_commands: <<~TEXT,
        Commands can generally be run using their full name, the first letter, or the first two letters.
        Exceptions:
        - search, replace, reset, and export can be run using their full name or the first three letters.
        - Study sessions and “print the current working directory” can only be started using their abbreviated forms.
        - Compound commands can be shortened to their initial letters (e.g., an for add-node).
        For plural forms, append -s.

        :?                         : Show help
        :credentials               : Manage credentials
        :update                    : Check/install update
        :reset                     : Reset selected deck
        :dedup                     : Remove duplicate cards
        :sounds                    : Toggle non-essential sounds
        :spinner                   : Toggle spinner
        :hover-focus               : Toggle focus follows mouse
        :switch-workspace          : Switch workspace
        :langs                     : Show available languages
        :lang [language]           : Set language
        :corners                   : Show available corners
        :corner [corner]           : Set corner
        :markers                   : Show available marker symbols
        :marker [marker]           : Set marker symbol
        :themes                    : Show available themes
        :theme [theme]             : Set theme
        :search                    : Search
        :replace                   : Replace
        :generate-contexts         : Generate contexts
        :fill-meanings             : Fill meanings (verbs table only)
        :add-node                  : Add item to the library
        :rename-node               : Rename item in the library
        :delete-nodes              : Delete node(s) from the library
        :add-card                  : Add card to a deck
        :edit-card                 : Edit card in a deck
        :delete-cards              : Delete card(s) from a deck
        :add-verb                  : Add verb
        :edit-verb                 : Edit verb
        :delete-verbs              : Delete verb(s)
        :cd                        : Cards drill
        :vd                        : Verbs drill
        :sd                        : Spot the Differences
        :qz                        : Quiz
        :mc                        : Multiple choice
        :pm                        : Play Memory
        :tk                        : Play Two of a Kind
        :pwd                       : Print the current working directory
        :lct                       : Load a custom theme
        :new                       : New library
        :o <filename>              : Load file
        :w [filename]              : Save, optionally to a new filename
        :wq                        : Save and quit
        :saveas <filename>         : Save as filename and use it as the current filename
        :import <filename>         : Import a CSV file
        :export                    : Export files in CSV or XML format
        :print                     : Print a deck
        :q                         : Quit
        :q!                        : Force quit without saving
      TEXT
      help_library: <<~TEXT,
        H, {, ←                         : Collapse
        L, }, →                         : Expand
        Control+P, K, ↑                 : Row up
        Control+N, J, ↓                 : Row down
        G, Home                         : Jump to top
        Shift+G, End                    : Jump to bottom
        Control+U, PageUp               : Page up
        Control+D, PageDown             : Page down
        Alt+N, Alt+P,
           Shift+J, Shift+K,
           Shift+↓, Shift+↑,
           Control+Shift+A
           Shift+M, Alt+Space,
           Shift+Home, Shift+End,
           Shift+PageUp, Shift+PageDown : Mark items for bulk deletion
        Enter                           : Go to deck
        Shift+F10                       : Open contextmenu
        A, +, F7, Alt+Enter             : Add item
        Shift+R, F2, Shift+Enter        : Rename item
        Backspace, -, F8                : Delete item(s)
        =                               : Speak current term
        /, Control+F, F                 : Search
        \\, Control+H, Shift+F           : Search and replace
        N, Control+N, J, ↓              : Search next
        Shift+N, Control+P, J, ↑        : Search previous
        Control+Z                       : Undo
        Control+Y, Shift+Control+Z      : Redo
        M                               : Switch modus
        D                               : Remove duplicates from selected deck(s)
        R                               : Reset selected deck(s)
        Alt+1, Alt+2, Alt+3,
           Alt+4, Alt+5                 : Start a study session with the selected deck
      TEXT
      help_deck: <<~TEXT,
        Control+P, K, ↑                 : Row up
        Control+N, J, ↓                 : Row down
        G, Home                         : Jump to top
        Shift+G, End                    : Jump to bottom
        Control+U, PageUp               : Page up
        Control+D, PageDown             : Page down
        Alt+N, Alt+P,
           Shift+J, Shift+K,
           Shift+↓, Shift+↑,
           Control+Shift+A
           Shift+M, Alt+Space,
           Shift+Home, Shift+End,
           Shift+PageUp, Shift+PageDown : Mark cards for bulk deletion
        Shift+Enter                     : Go to library
        Shift+F10                       : Open contextmenu
        Space                           : (De)select card(s)
        A, +, F7, Alt+Enter             : Add card
        Enter, E, F2                    : Edit card
        Backspace, -, F8                : Delete card(s)
        /, Control+F, F                 : Search
        \\, Control+H, Shift+F           : Search and replace
        N, Control+N, J, ↓              : Search next
        Shift+N, Control+P, K, ↑        : Search previous
        Control+Z                       : Undo
        Control+Y, Control+Shift+Z      : Redo
        1, 2, 3, 4                      : Sort column
        M                               : Switch modus
        D                               : Remove duplicates from selected deck(s)
        R                               : Reset selected deck(s)
        Alt+1, Alt+2, Alt+3,
           Alt+4, Alt+5                 : Start a study session
      TEXT
      help_verbs: <<~TEXT,
        Control+P, K, ↑                 : Row up
        Control+N, J, ↓                 : Row down
        G, Home                         : Jump to top
        Shift+G, End                    : Jump to bottom
        Control+U, PageUp               : Page up
        Control+D, PageDown             : Page down
        Alt+N, Alt+P,
           Shift+J, Shift+K,
           Shift+↓, Shift+↑,
           Control+Shift+A
           Shift+M, Alt+Space,
           Shift+Home, Shift+End,
           Shift+PageUp, Shift+PageDown : Mark verbs for bulk deletion
        Esc                             : Return to library/deck
        F9                              : Edit table
        F6                              : Open language menu
        Shift+F10                       : Open contextmenu
        Space                           : (De)select verb(s)
        A, +, F7, Alt+Enter             : Add verb
        Enter, E, F2                    : Edit verb
        Backspace, -, F8                : Delete verb(s)
        /, Control+F, F                 : Search
        \\, Control+H, Shift+F           : Search and replace
        N, Control+N, J, ↓              : Search next
        Shift+N, Control+P, K, ↑        : Search previous
        Control+Z                       : Undo
        Control+Y, Control+Shift+Z      : Redo
        Number                          : Sort column
        D                               : Remove duplicates from selected verb(s)
        R                               : Reset selected verb(s)
        Alt+1                           : Drill verbs
        Alt+2                           : Spot the Differences
      TEXT
      help_study: <<~TEXT,
        D  = Drill
        DV = Drill verbs
        Q  = Quiz
        MC = Multiple Choice
        PM = Play Memory
        TK = Two of a Kind
        SD = Spot the Differences

        A study session is completed when all cards / verbs are:
        - memorized, without time pressure (D, DV);
        - have been tested within time (Q, MC SD); or
        - are paired as a pair in the Memory or Two of a Kind game (PM, TK).
        Note: The J and K keys are used in PM to enter codes.

        Control+F, L, →    : Right side (SD)
        Control+B, H, ←    : Left side (SD)
        Control+P, K, ↑    : Row up (D, DV, PM, TK, SD)
        Control+N, J, ↓    : Row down (D, DV, PM, TK, SD)
        G, Home            : Jump to top / beginning (D, DV, PM, TK)
        Shift+G, End       : Jump to bottom / end (D, DV, PM, TK)
        Control+U PageUp   : Page up (D, DV, PM, TK)
        Control+D PageDown : Page down (D, DV, PM, TK)
        F4                 : Toggle show context (D, Q, MC, PM, TK)
        F5                 : Pause
        S                  : Switch seconds timer (D)
        T                  : Toggle timer (D)
        Space, Enter       : Show answer (D, DV, Q, SD) or ask / give card (TK)
        1, 2, 3, 4         : Answer (MC)
        Tab                : Exclude card from future exercises (D, DV, Q, MC, SD), show next card (Q, MC) or: I don’t have that card (TK)
        F2                 : Edit
        =                  : Speak current term / verb
      TEXT
      help_input_fields: <<~TEXT
        === EDITING ===
           Control+X                  : Cut the selected text and copy it to the system clipboard.
           Control+Y, Control+Shift+Z : Redo (Control+Shift+Z doesn't work in all terminals).
           Control+Z                  : Undo.
           Control+T                  : Swap the character behind the insertion point with the character in front of the insertion point.

        === NAVIGATION ===
           Control+F, →               : Move one character forwards.
           Control+B, ←               : Move one character backwards.
           Fn+↑, Fn+←,
              Alt+↑, Control+A        : Move the insertion point to the beginning of the line.
           Fn+↓, Fn+→,
              Alt+↓, Control+E        : Move the insertion point to the end of the line.
           Alt+F, Alt+←               : Move the insertion point to the beginning of the previous word.
           Alt+B, Alt+→               : Move the insertion point to the end of the next word.
           Control+L                  : Centre the insertion point in the text.
           Tab, Control+P             : Next inputfield.
           Backtab, Control+N         : Previous inputfield.

        === REMOVING TEXT ===
           Control+W, Alt+Backspace   : Delete the word to the left of the insertion point.
           Alt+D, Fn+Alt+Backspace    : Delete the word to the right of the insertion point.
           Control+H, Backspace       : Delete the character to the left of the insertion point.
           Control+D, Fn+Backspace    : Delete the character to the right of the insertion point.
           Control+K                  : Delete text from the right of the insertion point to the end of the line.
           Control+U                  : Delete text from the insertion point to the beginning of the line.

        === SELECTING TEXT ===
           Control+Shift+A            : Select all text.
           Shift+↑, Fn+Shift+↑,
              Fn+Shift+←, Alt+Shift+↑ : Extend text selection to the beginning of the line.
           Shift+↓, Fn+Shift+↓,
              Fn+Shift+→, Alt+Shift+↓ : Extend text selection to the end of the line.
           Control+Shift+F, Shift+→   : Extend text selection one character to the right.
           Control+Shift+B, Shift+←   : Extend text selection one character to the left.
           Alt+Shift+F, Alt+Shift+→   : Extend text selection to the end of the current word, then to the end of the following word if pressed again.
           Alt+Shift+B, Alt+Shift+←   : Extend text selection to the beginning of the current word, then to the beginning of the following word if pressed again.
           Control+Shift+L            : Extend the text selection to the centre of the text.
      TEXT
    },
    nl: {
      menu_app_name: '%<app_name>s',
      menu_help: 'Help',
      sub_menu_about: 'Over',
      sub_menu_credentials: 'Toegangsgegevens',
      sub_menu_update: 'Bijwerken',
      sub_menu_quit: 'Afsluiten',
      sub_menu_visit_website: 'Bezoek website',
      sub_menu_compose_support_email: 'Supportmail schrijven',
      menu_title: 'Menu F10',
      about_title: 'Over',
      table_title: 'Kaartenbak ]',
      verb_table_title: 'Werkwoorden',
      verb_table_new: 'Nieuwe werkwoordentabel',
      verb_table_language_placeholder: 'Taalcode: en, de of ru',
      verb_table_name_placeholder: 'Naam van de tabel',
      verb_table_language_error: 'Kies en, de of ru en vul een tabelnaam in.',
      custom_verb_table_new_title: 'Nieuwe tabel',
      custom_verb_table_edit_title: 'Tabel bewerken',
      custom_verb_table_language_placeholder: 'Taalcode (bijv. en)',
      custom_verb_table_columns_placeholder: 'Kolommen, gescheiden door komma’s',
      custom_verb_table_delete_placeholder: 'Typ hier DELETE om deze tabel te verwijderen',
      custom_verb_table_delete_confirm_title: 'Verwijderen bevestigen',
      custom_verb_table_delete_confirm_message: 'Weet je zeker dat je deze werkwoordtabel wilt verwijderen?',
      custom_verb_table_deleted_message: 'Werkwoordtabel verwijderd.',
      custom_verb_table_required_error: 'Vul een taalcode en ten minste één kolom in.',
      custom_verb_table_standard_language_error: 'Deze taalcode wordt al gebruikt door een standaardwerkwoordentabel.',
      custom_verb_table_duplicate_language_error: 'Deze taalcode wordt al gebruikt door een andere werkwoordentabel.',
      custom_verb_table_edit_only_error: 'Alleen aangepaste werkwoordentabellen kunnen worden bewerkt.',
      tree_title: 'Bibliotheek [',
      print_header: 'Kaartenbak',
      drag_and_drop_sources: 'bronnen',
      drag_and_drop_decks: 'kaartenbakken',
      drag_and_drop_cards: 'kaarten',
      statusbar_speech_command_not_configured: 'Spraak niet geconfigureerd (gebruik --speech-command en --speech-voice)',
      statusbar_update_available: 'Nieuwe versie beschikbaar: %{version}',
      statusbar_update_checking: 'Controleren op updates…',
      statusbar_update_installing: 'Update installeren…',
      statusbar_update_none: 'SlovoKlad is bijgewerkt tot de nieuwste versie.',
      statusbar_update_confirm: 'Versie %{version} is beschikbaar. Nu bijwerken? (y/n)',
      statusbar_update_cancelled: 'Bijwerken geannuleerd.',
      statusbar_update_error: 'Bijwerken mislukt: %{error}',
      statusbar_update_local_changes: 'Bijwerken niet mogelijk: programmabestanden zijn aangepast.',
      statusbar_update_not_configured: 'Updates voor executables zijn nog niet geconfigureerd.',
      statusbar_speech_command_missing_placeholders: 'Sjabloon voor spraakopdrachten moet {text} en {voice} bevatten',
      statusbar_speech_text_too_long: 'Tekst is te lang voor spraaksynthese (maximaal 10.000 tekens)',
      statusbar_speech_command_not_found: 'Spraakopdracht niet gevonden',
      statusbar_speech_command_invalid: 'Ongeldig sjabloon voor spraakopdrachten',
      statusbar_speech_engine_loading: 'Spraakengine wordt geladen; de eerste keer kan even duren',
      statusbar_speech_language_not_supported: 'Silero ondersteunt alleen Russisch!',
      statusbar_no_change: 'Geen wijziging',
      statusbar_already_set: 'al ingesteld',
      statusbar_one_node_deleted: '1 knooppunt verwijderd.',
      statusbar_multiple_nodes_deleted: '%{count} knooppunten verwijderd.',
      statusbar_add_nodes_can_only_be_used_in_library: 'Knooppunten kunnen alleen in de bibliotheek worden toegevoegd',
      statubasr_delete_nodes_can_only_be_used_in_library: 'Knooppunten kunnen alleen in de bibliotheek worden verwijderd',
      statusbar_rename_nodes_can_only_be_used_in_library: 'Knooppunten kunnen alleen in de bibliotheek worden hernoemd',
      statusbar_add_can_only_be_used_in_decks: 'Kaarten kunnen alleen in een deck worden toegevoegd',
      statusbar_edit_can_only_be_used_in_decks: 'Kaarten kunnen alleen in een deck worden bewerkt',
      statusbar_delete_can_only_be_used_in_decks: 'Kaarten kunnen alleen in een deck worden verwijderd',
      statusbar_one_card_deleted: '1 kaart verwijderd.',
      statusbar_one_verb_entry_deleted: '1 werkwoordregel verwijderd.',
      statusbar_multiple_cards_deleted: '%{count} kaarten verwijderd.',
      statusbar_multiple_verb_entries_deleted: '%{count} werkwoordregels verwijderd.',
      statusbar_remove_duplicates_from: 'Alle dubbele kaarten verwijderen uit',
      statusbar_x_duplicates_removed: 'dubbele kaarten verwijderd',
      statusbar_no_duplicates_found_in: 'Geen dubbele kaarten gevonden in',
      statusbar_no_duplicates_found_in_selection: 'De selectie bevat geen dubbele kaarten',
      statusbar_duplicates_removed_from: 'dubbele kaarten succesvol verwijderd uit',
      statusbar_nothing_to_reset_in: 'Niets te resetten in',
      statusbar_selected_items: 'geselecteerde onderdelen',
      statusbar_reset_success: 'kaarten succesvol gereset in',
      statusbar_reset_all_in: 'Alle kaartenbakken resetten in',
      statusbar_contains_sub_decks: 'bevat onderliggende kaartenbakken (voeg ! toe om te forceren)',
      statusbar_title: 'Commando :',
      statusbar_new_no_write_last_change: 'Niet opgeslagen sinds de laatste wijziging (add ! to overridevoeg ! toe om te forceren)',
      statusbar_saved: 'Opgeslagen',
      statusbar_new_file: '[Nieuw]',
      statusbar_written: 'Weggeschreven',
      statusbar_opened: 'Bestand succesvol ingeladen',
      statusbar_lines_unit: 'regels',
      statusbar_bytes_unit: 'bytes',
      statusbar_imported: 'Succesvol geïmporteerd',
      statusbar_imported_into: 'kaarten in',
      statusbar_argument_required: 'Argument vereist',
      statusbar_saveas_argument_required: ':saveas <bestandsnaam>',
      statusbar_open_argument_required: ':open <bestandsnaam>',
      statusbar_theme_argument_required: ':thema <bestandsnaam>',
      statusbar_import_argument_required: ':import <filename>',
      statusbar_file_not_found: 'Bestand niet gevonden',
      statusbar_theme_not_found: 'Thema niet gevonden',
      statusbar_theme_hash_error: 'Thema moet een geldige Hash met sleutel-waardeparen retourneren',
      statusbar_yaml_hash_error: 'De YAML-gegevens hebben geen geldige Hash-structuur',
      statusbar_file_removed_or_deleted: 'Bestand is verplaatst of verwijderd',
      statusbar_theme_error: 'Ongeldige themastructuur',
      statusbar_theme_syntax_error: 'Syntaxisfout(en) gevonden',
      statusbar_no_filename_known: 'Geen bestandnaam bekend',
      statusbar_save_not_dirty: 'Geen wijzigingen',
      statusbar_unexpected_extension: 'Afwijkende extensie (voeg ! toe om te overschrijven)',
      statusbar_already_exists: 'Bestand bestaat al (voeg ! toe om te overschrijven)',
      statusbar_quit_warning: 'Niet-opgeslagen wijzigingen — typ :q! op de commandoregel om toch af te sluiten!',
      statusbar_error: 'Fout',
      statusbar_save_error: 'Fout',
      statusbar_write_error: 'Fout',
      statusbar_write_blocked_unreadable: 'Opslaan geblokkeerd: de huidige bibliotheek kon niet worden geladen; gebruik w! alleen als je deze wilt overschrijven',
      statusbar_open_error: 'Fout',
      statusbar_empty_file_error: 'Leeg gegevensbestand (0 bytes)',
      statusbar_import_error: 'Fout',
      statusbar_print_error: 'Fout',
      statusbar_not_a_source_or_deck: 'geen bron of kaartenbak geselecteerd',
      statusbar_no_deck_selected: 'Geen kaartenbak geselecteerd',
      statusbar_dir_not_exists: 'map bestaat niet',
      statusbar_import_no_valid_csv: 'Het CSV-bestand is ongeldig of staat niet in de juiste volgorde',
      statusbar_include_header: 'Inclusief koptekst? (y/n)',
      statusbar_export_success: 'Ingepakt',
      statusbar_template_file_error: 'Afdruksjabloon genereren mislukt',
      statusbar_printed_from: 'kaarten uit',
      statusbar_exported_decks: 'kaartenbakken',
      statusbar_exported_cards: 'kaarten',
      statusbar_exported_into: 'into',
      statusbar_export_error: 'Fout',
      statusbar_choose_format: 'Kies formaat',
      statusbar_format: '<1> CSV of <2> XML',
      statusbar_deck_not_empty: 'Kaartenbak bevat al kaarten. Toch toevoegen? (y/n)',
      statusbar_table_error: 'Fout',
      statusbar_deck_empty: 'Lege kaartenbak',
      statusbar_save_confirmation: 'Toch opslaan? (y/n)',
      statusbar_sounds_on: 'Geluiden: aan',
      statusbar_sounds_off: 'Geluiden: uit',
      statusbar_spinner_on: 'Spinner: aan',
      statusbar_spinner_off: 'Spinner: uit',
      statusbar_hover_focus_on: 'Hoverfocus: aan',
      statusbar_hover_focus_off: 'Hoverfocus: uit',
      statusbar_replace_with: 'Vervangen door',
      statusbar_unknown_command: 'Onbekend commando',
      statusbar_show_active_corner: 'Actieve hoekstijl',
      statusbar_show_active_theme: 'Actief thema',
      statusbar_show_active_lang: 'Actieve taal',
      statusbar_show_active_marker: 'Actieve markerstijl',
      statusbar_corner_not_available: 'Hoekstijl niet beschikbaar',
      statusbar_theme_not_available: 'Thema niet beschikbaar',
      statusbar_lang_not_available: 'Taal niet beschikbaar',
      statusbar_marker_not_available: 'Markerstijl niet beschikbaar',
      statusbar_corners: 'Hoekstijlen',
      statusbar_available_corners: 'plain, rounded',
      statusbar_languages: 'Languages',
      statusbar_available_languages: 'en, nl',
      statusbar_themes: "Thema's",
      statusbar_available_themes: 'default, bw, cga, crt, amber, borland, teletext, c64, tos, terminal',
      statusbar_markers: 'Markerstijlen',
      statusbar_available_markers: 'cross, block, plus, asterisk',
      statusbar_corner_succes: 'Vensterhoeken succesvol ingesteld op',
      statusbar_theme_succes: 'Thema succesvol ingesteld op',
      statusbar_lang_succes: 'Taal succesvol ingesteld op Nederlands',
      statusbar_marker_succes: 'Markerstijl succesvol ingesteld op',
      statusbar_no_cards_available: 'Geen kaarten beschikbaar',
      statusbar_not_enough_cards_selected: 'Er zijn niet genoeg kaarten gemarkeerd',
      statusbar_two_of_a_kind_min_cards: 'Selecteer eerst minimaal 4 kaarten',
      statusbar_multiple_choice_min_cards: 'Selecteer eerst minimaal 4 kaarten',
      statusbar_two_of_a_kind_start_failed: 'Two of a Kind kon niet worden gestart. Controleer of er voldoende kaarten beschikbaar zijn.',
      table_header_field1: 'Leren',
      table_header_field2: 'Term',
      table_header_field3: 'Context',
      table_header_field4: 'Betekenis',
      verb_all_fields_required: 'Alle velden zijn verplicht',
      table_title_add_card: 'Kaartenbak: toevoegen',
      table_title_edit_card: 'Kaartenbak: bewerken',
      statusbar_modification_eror: 'Error',
      statusbar_term_meaning_required: 'Term en betekenis zijn vereist',
      statusbar_query_required: 'Zoekopdracht is vereist',
      statusbar_name_required: 'Naam is vereist',
      table_placeholder_term: 'Term',
      table_placeholder_context: 'Context',
      table_placeholder_meaning: 'Betekenis',
      tree_title_rename: 'Bibliotheek: hernoemen',
      tree_context_undo: 'Herstel',
      tree_context_redo: 'Herstel ongedaan maken',
      tree_context_add: 'Toevoegen',
      tree_context_rename: 'Hernoemen',
      tree_context_delete: 'Verwijderen',
      context_reset: 'Resetten',
      context_dedup: 'Ontdubbelen',
      tree_context_collapse: 'Inklappen',
      tree_context_expand: 'Uitklappen',
      tree_context_study: 'Studeren',
      tree_context_search: 'Zoeken',
      tree_context_replace: 'Vervangen',
      tree_context_generate_contexts: 'Contexten genereren',
      table_context_undo: 'Herstel',
      table_context_redo: 'Herstel ongedaan maken',
      table_context_add: 'Toevoegen',
      table_context_rename: 'Bewerken',
      table_context_delete: 'Verwijderen',
      table_context_sort: 'Sorteren',
      table_context_search: 'Zoeken',
      table_context_replace: 'Vervangen',
      table_context_speak: 'Uitspreken',
      table_context_study: 'Studeren',
      table_context_generate_contexts: 'Contexten genereren',
      table_context_fill_meanings: 'Betekenissen invullen',
      context_generation_language_title: 'Taal',
      context_generation_language_placeholder: 'Taalcode (bijv. nl)',
      verb_meaning_route_title: 'Betekenissen invullen — vertaalmethode',

      verb_meaning_route_invalid: 'Ongeldige keuze.',
      verb_meaning_fill_mode_title: 'Betekenissen invullen — kies een actie',
      verb_meaning_fill_mode_placeholder: 'Kies actie: <1> Alleen lege velden invullen <2> Alles vervangen.',
      verb_meaning_fill_mode_invalid: 'Ongeldige keuze.',
      cygnet_download_title: 'Cygnet-database downloaden?',
      cygnet_download_placeholder: 'Cygnet downloaden (ongeveer 90 MB)? (y/n)',
      cygnet_download_invalid: 'Ongeldige keuze.',
      cygnet_download_declined: 'Download van Cygnet geweigerd. Start Betekenissen invullen opnieuw en kies <2> Google Translate.',
      verb_meaning_replace_confirm: 'Alle bestaande betekenissen vervangen, ook handmatig ingevoerde? (y/n)',
      statusbar_context_generation_invalid_language: 'Voer een geldige ISO 639-1-taalcode in (bijv. nl).',
      cloudflare_credentials_title: 'Toegangsgegevens',
      cloudflare_worker_tooltip: 'Voor het genereren van contexten met AI is een Cloudflare Worker vereist.',
      statusbar_cloudflare_credentials_saved: 'Cloudflare AI-gegevens opgeslagen.',
      statusbar_context_generation_started: 'Contexten worden op de achtergrond vertaald…',
      statusbar_context_generation_running: 'Contextgeneratie is al bezig.',
      statusbar_context_generation_completed: 'Contextgeneratie voltooid: %{generated} toegevoegd, %{failed} mislukt, %{language_undetermined} talen niet vastgesteld.',
      statusbar_context_generation_failed: 'Contextgeneratie mislukt',
      statusbar_nothing_to_do: 'Niets te doen.',
      statusbar_fill_meanings_requires_verb_table: 'Dit commando werkt alleen wanneer de werkwoordentabel zichtbaar is.',
      statusbar_verb_meaning_fill_started: 'Werkwoordbetekenissen worden op de achtergrond bijgewerkt…',
      statusbar_verb_meaning_fill_completed_cygnet: 'Werkwoordbetekenissen bijgewerkt: %{filled} bijgewerkt, %{failed} geen werkwoordkoppeling gevonden.',
      statusbar_verb_meaning_fill_completed_google: 'Werkwoordbetekenissen bijgewerkt: %{filled} bijgewerkt, %{failed} niet bevestigd.',
      statusbar_verb_meaning_fill_failed: 'Invullen van werkwoordbetekenissen mislukt',
      statusbar_verb_meaning_language_undetermined: 'De taal van de bestaande betekenissen kon niet worden vastgesteld. Voeg minstens vijf betekenissen toe of probeer het opnieuw.',
      form_context_cut: 'Knippen',
      form_context_copy: 'Kopiëren',
      form_context_paste: 'Plakken',
      study_session_exit: 'Afsluiten',
      statusbar_form_error: 'Fout',
      statusbar_no_name_specified: 'geen naam vermeld',
      hint: '⇥ Tab: Wissel veld, ↵ Enter: OK, Esc: Annuleren',
      statusbar_search_error: 'Fout',
      statusbar_replace_error: 'Fout',
      statusbar_invalid_regex: 'Ongeldige reguliere expressie',
      search_title_verbs: 'Werkwoorden: zoeken',
      search_and_replace_title_verbs: 'Werkwoorden: zoeken en vervangen',
      search_title_table: 'Kaartenbak: zoeken',
      search_title_tree: 'Bibliotheek: zoeken',
      search_and_replace_title_table: 'Kaartenbak: zoeken en vervangen',
      search_and_replace_title_tree: 'Bibliotheek: zoeken en vervangen',
      search_placeholder: 'Zoeken…',
      replace_placeholder: 'Vervangen door…',
      search_case_sensitive: 'Hoofdlettergevoelig',
      search_regex: 'Regex',
      search_all: 'Alles',
      search_ignore_accents: 'Accenten negeren',
      statusbar_no_query_specified: 'geen zoekopdracht vermeld',
      statusbar_no_results_found: 'geen resultaten gevonden',
      statusbar_search_term_not_found: 'Geen resultaten voor',
      statusbar_replace_term_not_found: 'Niets te vervangen voor',
      alert_title: 'Waarschuwing',
      alert_library_not_loaded: 'Bibliotheek niet geladen',
      alert_library_file_not_found: 'Bestand niet gevonden',
      alert_library_missing_new: 'Er wordt een nieuwe, lege bibliotheek gebruikt. Deze wordt aangemaakt zodra je opslaat.',
      alert_library_file_unreadable: 'Bestand kon niet worden gelezen',
      alert_config_err_msg: "Fout inladen voorkeuren.\n\nApp starten met standaardwaarden",
      alert_ok: 'Druk op <Enter> om door te gaan',
      alert_cancel_ok: 'Druk op <Enter> om te bevestigen of op <Esc> om te annuleren',
      statusbar_study_session_error: 'Fout',
      statusbar_deck_study_unavailable: 'Kaartstudiecommando\'s zijn niet beschikbaar in de Werkwoorden-werkruimte.',
      statusbar_verb_study_unavailable: 'Werkwoordstudiecommando\'s zijn niet beschikbaar in de Kaartenbak-werkruimte.',
      statusbar_study_memory_limit_reached: 'Het maximaal toegestane aantal kaarten in het memoryspel is',
      study_two_of_a_kind_title_give_card: 'ENTER = GEEF KAART',
      study_two_of_a_kind_title_no_card: 'TAB = HEB IK NIET',
      study_two_of_a_kind_title_wait: 'WACHT…',
      study_two_of_a_kind_title_start: 'ENTER = START',
      study_two_of_a_kind_title_ask_again: 'ENTER = OPNIEUW VRAGEN',
      study_two_of_a_kind_title_ask: 'ENTER = VRAGEN',
      study_two_of_a_kind_title_you_have_it: 'JE HEBT DE KAART!',
      statusbar_study_two_of_a_kind_warning: 'Je hebt de kaart—geef die af',
      statusbar_study_two_of_a_kind_user: 'Gebruiker',
      statusbar_study_two_of_a_kind_computer: 'Computer',
      study_status_screen_quiz: 'QUIZ',
      study_status_screen_drill: 'KAARTEN STAMPEN',
      study_status_screen_verb_drill: 'WERKWOORDEN STAMPEN',
      study_status_screen_spot_differences: 'ZOEK DE VERSCHILLEN',
      study_status_screen_multiple_choice: 'MEERKEUZE VRAGEN',
      study_status_screen_play_memory: 'MEMORYSPEL',
      study_status_screen_play_two_of_a_kind: 'DUOSPEL',
      study_status_screen_flashcards: 'OVERHOORKAARTEN', # alternatief: LEERKAARTEN
      study_status_screen_verbs: 'WERKWOORDEN',
      study_status_screen_start: 'Selecteer een niveau <1–3>',
      study_status_screen_finished: 'Druk op een willekeurige toets om verder te gaan',
      study_status_screen_exercise_completed: 'Oefening voltooid',
      study_status_screen_memory_game_completed: 'Alle paren gevonden',
      study_status_screen_passed: 'Goed gedaan',
      study_status_screen_failed: 'Probeer het later nog eens',
      study_multiple_choice_right: 'Goed',
      study_multiple_choice_wrong: 'Fout',
      study_modus_front: 'VKT',
      study_modus_back: 'AKT',
      study_modus_alternate: 'AFW',
      study_modus_mixed: 'MIX',
      study_quiz_front: 'Voorkant',
      study_quiz_back: 'Achterkant',
      study_question: 'V:',
      study_answer: 'A:',
      study_context: 'Context: ',
      study_context_not_available: 'n.b.',
      study_drill_title: 'Kaarten stampen',
      study_verb_drill_title: 'Werkwoorden stampen',
      study_spot_differences_title: 'Zoek de verschillen',
      study_spot_differences_instruction: 'TAB = UITSLUITEN · ENTER = KIEZEN',
      study_spot_differences_first_choice: 'TAB = UITSLUITEN · 1E KEUZE',
      study_spot_differences_second_choice: 'TAB = UITSLUITEN · 2E KEUZE',
      study_spot_differences_right: 'GOED',
      study_spot_differences_wrong: 'FOUT',
      spot_differences_need_two_verbs: 'Selecteer minstens twee werkwoorden met ingevulde vervoegingen',
      spot_differences_need_two_columns: 'Deze oefening vereist minstens twee vervoegingskolommen',
      verb_drill_choose_direction: 'Kies de voorkant: 1 = Infinitief · 2 = Betekenis',
      verb_drill_no_table: 'Er is geen verb-table geselecteerd',
      verb_drill_select_rows: 'Markeer eerst een of meer werkwoorden.',
      cards_drill_select_rows: 'Markeer eerst een of meer kaarten',
      study_drill_title_instruction: 'TAB = UITSLUITEN · ENTER = TONEN',
      study_quiz_title: 'Overhoren',
      study_quiz_title_instruction: 'TAB = UITSLUITEN · ENTER = ANTWOORD',
      study_multiple_choice_title_instruction: 'TAB = UITSLUITEN · 1–4 = KIEZEN',
      study_quiz_title_answer: 'ANTWOORD · WACHT…',
      study_multiple_choice_title: 'Meerkeuzevragen',
      study_play_memory_title: 'Speel Memory',
      study_memory_title_turn_card: 'DRAAI EEN KAART OM',
      study_memory_title_turn_next: 'DRAAI DE VOLGENDE KAART OM',
      study_memory_title_pair: 'HET IS EEN PAAR',
      study_memory_title_not_pair: 'HET IS GEEN PAAR',
      study_play_two_of_a_kind_title: 'Speel Duo',
      statusbar_difficulty: 'Moeilijkheidsgraad',
      statusbar_levels: '<1> makkelijk <2> gemiddeld <3> moeilijk',
      statusbar_good_luck: 'Veel succes',
      statusbar_test_about_to_begin: 'De test gaat beginnen',
      statusbar_min_req_cards: 'Selecteer een kaartenbak met minstens 4 kaarten',
      study_test_passed: 'Test geslaagd',
      study_test_failed: 'Test niet geslaagd',
      study_test_completed_on_time: 'op tijd afgerond',
      study_test_time_up: 'de tijd is om',
      help_main_title: 'Help',
      help_startup_screen_title: 'Help (2): opstartscherm',
      help_main_screen_title: 'Help (3): hoofdscherm',
      help_commands_title: "Help (4): commando's",
      help_library_title: 'Help (5): bibliotheek',
      help_deck_title: 'Help (6): kaartenbak',
      help_verbs_title: 'Help (7): werkwoorden',
      help_study_title: 'Help (8): studeren',
      help_input_fields_title: 'Help (9): invoervelden',
      mail_subject: '%<app_name>s-supportverzoek',
      about_message: <<~TEXT,
        %<app_name>s

        Een interactief TUI-dashboard en hulpmiddel om talen te leren

        Versie %<app_version>s

        Ontwikkeld met Ruby %<ruby_version>s
        Gebruikt Ratatui Ruby %<ratatui_ruby_version>s

        Copyright (c) %<app_copyright_year>s Edwin H. Jonkvorst.
        Alle rechten voorbehouden.
      TEXT
      help_main: <<~TEXT,
        1 : Dit help menu
        2 : Opstartscherm
        3 : Hoofdscherm
        4 : Commando's
        5 : Bibliotheek
        6 : Kaartenbak
        7 : Werkwoorden
        8 : Studeren
        9 : Invoervelden
      TEXT
      help_startup_screen: <<~TEXT,
        F       : Volgend font
        Shift+F : Vorig font
        R       : Logo tonen
        T       : Volgend thema
        Shift+T : Vorig thema
      TEXT
      help_main_screen: <<~TEXT,
        ?       : Help
        :       : Menu
        [       : Bibliotheek
        ]       : Kaartenbak
        Tab     : Volgend paneel
        Backtab : Vorig paneel
        >       : Werkwoordentabel openen
        <       : Terug naar bibliotheek/kaartenbak
        Shift+A : Afwisselende rijkleuren aan/uit
        C       : Hoekstijl wisselen (afgerond/recht)
        Shift+H : Focus volgen bij muisbeweging aan/uit
        I       : Spinner aan/uit
        S       : Volgend markeersymbool
        T       : Volgend thema
        Shift+T : Vorig thema
        |       : Verticale scheidingslijnen aan/uit
        F3      : Handgeschreven letterstijl aan/uit
      TEXT
      help_commands: <<~TEXT,
        Commando’s kunnen doorgaans worden uitgevoerd met hun volledige naam, de eerste letter of de eerste twee letters.
        Uitzonderingen:
        - search, replace, reset en export worden uitgevoerd met hun volledige naam of de eerste drie letters.
        - Studiesessies en 'print the current working directory' kunnen alleen worden gestart met de verkorte aanduidingen.
        - Samengestelde commando’s kunnen worden afgekort tot hun beginletters (bijv. an voor add-node).
        Bij meervoudsvormen voeg je een -s toe.

        :?                         : Toon help
        :credentials               : Toegangsgegevens beheren
        :update                    : Update zoeken/installeren
        :reset                     : Reset geselecteerde kaartenbak
        :dedup                     : Dubbele kaarten verwijderen
        :sounds                    : Zet niet-essentiële geluiden aan/uit
        :spinner                   : Zet spinner aan/uit
        :hover-focus               : Zet focus volgen bij muisbeweging aan/uit
        :switch-workspace          : Wissel werkruimte
        :langs                     : Toon beschikbare talen
        :lang [language]           : Taal instellen
        :corners                   : Toon beschikbare hoekstijlen
        :corner [corner]           : Hoekstijl instellen
        :markers                   : Toon beschikbare markeringstekens
        :marker [marker]           : Markeringsteken instellen
        :themes                    : Toon beschikbare thema's
        :theme [theme]             : Thema instellen
        :search                    : Zoeken
        :replace                   : Vervangen
        :generate-contexts         : Contexten genereren
        :fill-meanings             : Betekenissen invullen (alleen werkwoordentabel)
        :add-node                  : Item aan de bibliotheek toevoegen
        :rename-node               : Item in de bibliotheek hernoemen
        :delete-nodes              : Items(s) uit de bibliotheek verwijderen
        :add-card                  : Kaart aan een kaartenbak toevoegen
        :edit-card                 : Kaart in een kaartenbak bewerken
        :delete-cards              : Kaart(en) uit een kaartenbak verwijderen
        :add-verb                  : Werkwoord toevoegen
        :edit-verb                 : Werkwoord bewerken
        :delete-verbs              : Werkwoord(en) verwijderen
        :cd                        : Kaarten stampen
        :vd                        : Werkwoorden stampen
        :sd                        : Zoek de verschillen
        :qz                        : Overhoren
        :mc                        : Meerkeuzevragen
        :pm                        : Speel Memory
        :tk                        : Speel Duo
        :lct                       : Aangepast thema laden
        :pwd                       : Print de huidige werkmap
        :new                       : Nieuwe bibliotheek
        :o <filename>              : Bestand inladen
        :w [filename]              : Opslaan, eventueel naar een nieuwe bestandsnaam
        :wq                        : Opslaan en afsluiten
        :saveas <filename>         : Opslaan als bestandsnaam en deze gebruiken als huidige bestandsnaam
        :import <filename>         : CSV-bestand importeren
        :export                    : Bestanden exporteren naar CSV- of XML-formaat
        :print                     : Kaartenbak afdrukken
        :q                         : Afsluiten
        :q!                        : Forceer afsluiten zonder opslaan
      TEXT
      help_library: <<~TEXT,
        H, {, ←                         : Inklappen
        L, }, →                         : Uitklappen
        Control+P, K, ↑                 : Rij omhoog
        Control+N, J, ↓                 : Rij omlaag
        G, Home                         : Spring naar het begin
        Shift+G, End                    : Spring naar het einde
        Control+U, PageUp               : Pagina omhoog
        Control+D, PageDown             : Pagina omlaag
        Alt+N, Alt+P,
           Shift+J, Shift+K,
           Shift+↓, Shift+↑,
           Control+Shift+A
           Shift+M, Alt+Space,
           Shift+Home, Shift+End,
           Shift+PageUp, Shift+PageDown : Markeer onderdelen voor bulk verwijdering
        Enter                           : Naar kaartenbak
        Shift+F10                       : Open contextmenu
        A, +, F7, Alt+Enter             : Onderdeel toevoegen
        Shift+R, F2, Shift+Enter        : Onderdeel hernoemen
        Backspace, -, F8                : Onderde(e)l(en) verwijderen
        =                               : Spreek huidige term uit
        /, Control+F, F                 : Zoeken
        \\, Control+H, Shift+F           : Zoeken en vervangen
        N, Control+N, J, ↓              : Zoek volgende
        Shift+N, Control+P, J, ↑        : Zoek vorige
        Control+Z                       : Herstel
        Control+Y, Shift+Control+Z      : Herstel ongedaan maken
        M                               : Wissel modus
        D                               : Dubbele kaarten uit geselecteerde kaartenbak(ken) verwijderen
        R                               : Geselecteerde kaartenbak(ken) resetten
        Alt+1, Alt+2, Alt+3,
           Alt+4, Alt+5                 : Start een studiesessie
      TEXT
      help_deck: <<~TEXT,
        Control+P, K, ↑                 : Rij omhoog
        Control+N, J, ↓                 : Rij omlaag
        G, Home                         : Spring naar het begin
        Shift+G, End                    : Spring naar het einde
        Control+U, PageUp               : Pagina omhoog
        Control+D, PageDown             : Pagina omlaag
        Alt+N, Alt+P,
           Shift+J, Shift+K,
           Shift+↓, Shift+↑,
           Control+Shift+A
           Shift+M, Alt+Space,
           Shift+Home, Shift+End,
           Shift+PageUp, Shift+PageDown : Markeer kaarten voor bulk verwijdering
        Shift+Enter                     : Naar bibliotheek
        Shift+F10                       : Open contextmenu
        Space                           : Kaart(en) (de)selecteren
        A, +, F7, Alt+Enter             : Kaart toevoegen
        Enter, E, F2                    : Kaart wijzigen
        Backspace, -, F8                : Kaart(en) verwijderen
        /, Control+F, F                 : Zoeken
        \\, Control+H, Shift+F           : Zoeken en vervangen
        N, Control+N, J, ↓              : Zoek volgende
        Shift+N, Control+P, K, ↑        : Zoek vorige
        Control+Z                       : Herstel
        Control+Y, Control+Shift+Z      : Herstel ongedaan maken
        Cijfer                          : Kolom sorteren
        M                               : Wissel modus
        D                               : Dubbele kaarten uit geselecteerde kaartenbak(ken) verwijderen
        R                               : Geselecteerde kaartenbak(ken) resetten
        Alt+1, Alt+2, Alt+3,
           Alt+4, Alt+5                 : Start een studiesessie
      TEXT
      help_verbs: <<~TEXT,
        Control+P, K, ↑                 : Rij omhoog
        Control+N, J, ↓                 : Rij omlaag
        G, Home                         : Spring naar het begin
        Shift+G, End                    : Spring naar het einde
        Control+U, PageUp               : Pagina omhoog
        Control+D, PageDown             : Pagina omlaag
        Alt+N, Alt+P,
           Shift+J, Shift+K,
           Shift+↓, Shift+↑,
           Control+Shift+A
           Shift+M, Alt+Space,
           Shift+Home, Shift+End,
           Shift+PageUp, Shift+PageDown : Markeer werkwoorden voor bulk verwijdering
        Esc                             : Terug naar bibliotheek/kaartenbak
        F9                              : Tabel bewerken
        F6                              : Open taalmenu
        Shift+F10                       : Open contextmenu
        Space                           : werkwoord(en) (de)selecteren
        A, +, F7, Alt+Enter             : werkwoord toevoegen
        Enter, E, F2                    : werkwoord wijzigen
        Backspace, -, F8                : werkwoord(en) verwijderen
        /, Control+F, F                 : Zoeken
        \\, Control+H, Shift+F           : Zoeken en vervangen
        N, Control+N, J, ↓              : Zoek volgende
        Shift+N, Control+P, K, ↑        : Zoek vorige
        Control+Z                       : Herstel
        Control+Y, Control+Shift+Z      : Herstel ongedaan maken
        Cijfer                           : Kolom sorteren
        D                               : Dubbele werkwoorden uit geselecteerde werkwoord(ken) verwijderen
        R                               : Geselecteerde werkwoord(ken) resetten
        Alt+1                           : Werkwoorden stampen
        Alt+2                           : Zoek de verschillen
      TEXT
      help_study: <<~TEXT,
        S  = Stampen
        WS = Werkwoorden stampen
        O  = Overhoren
        MK = Meerkeuzevragen
        SM = Speel Memory
        SD = Speel Duo
        ZV = Zoek de verschillen

        Een studiesessie met kaarten is voltooid als alle kaarten / werkwoorden:
        - uit het hoofd zijn geleerd, zonder tijdsdruk (S, WS);
        - zijn getest binnen de tijd (O, MK, ZV);
        - als paar zijn gekoppeld in het Memory- of Duo-spel (SM, SD).
        Opmerking: De J- en K-toetsen worden in SM gebruikt om codes in te voeren.

        Control+F, L, →     : Rechterzijde (ZV)
        Control+B, H, ←     : Linkerzijde (ZV)
        Control+P, K, ↑     : Rij omhoog (S, WS, SM, SD, ZV)
        Control+N, J, ↓     : Rij omlaag (S, WS, SM, SD, ZV)
        G, Home             : Spring naar het begin (S, WS, SM, SD, ZV)
        Shift+G, End        : Spring naar het einde (S, WS, SM, SD, ZV)
        Control+U, PageUp   : Pagina omhoog (S, WS, SM, SD)
        Control+D, PageDown : Pagina omlaag (S, WS, SM, SD)
        F4                  : Zet context tonen aan/uit (S, O, MK, SM, SD)
        F5                  : Pauzeren
        S                   : Wissel seconden timer (S)
        T                   : Zet timer aan/uit (S)
        Space, Enter        : Toon antwoord (S, WS, O, ZV) of vraag / geef kaart
        1, 2, 3, 4          : Antwoord (MK)
        Tab                 : Kaart uitsluiten van toekomstige oefeningen (S, WS, O, MK, ZV), toon volgende kaart (O, MK) of: die kaart heb ik niet (SD)
        F2                  : Bewerken
        =                   : Spreek huidige term / werkwoord uit
      TEXT
      help_input_fields: <<~TEXT
        === BEWERKEN ===
           Control+X                  : Knip de geselecteerde tekst en kopieer deze naar het systeemklembord.
           Control+Y, Control+Shift+Z : Opnieuw uitvoeren (Control+Shift+Z werkt niet in alle terminals).
           Control+Z                  : Ongedaan maken.
           Control+T                  : Verwissel het teken vóór de invoegpositie met het teken erna.

        === NAVIGATIE ===
           Control+F, →               : Verplaats de invoegpositie één teken naar rechts.
           Control+B, ←               : Verplaats de invoegpositie één teken naar links.
           Fn+↑, Fn+←,
              Alt+↑, Control+A        : Verplaats de invoegpositie naar het begin van de regel.
           Fn+↓, Fn+→,
              Alt+↓, Control+E        : Verplaats de invoegpositie naar het einde van de regel.
           Alt+F, Alt+→               : Verplaats de invoegpositie naar het einde van het volgende woord.
           Alt+B, Alt+←               : Verplaats de invoegpositie naar het begin van het vorige woord.
           Control+L                  : Plaats de invoegpositie in het midden van de tekst.
           Tab, Control+P             : Ga naar het volgende invoerveld.
           Backtab, Control+N         : Ga naar het vorige invoerveld.

        === TEKST VERWIJDEREN ===
           Control+W, Alt+Backspace   : Verwijder het woord links van de invoegpositie.
           Alt+D, Fn+Alt+Backspace    : Verwijder het woord rechts van de invoegpositie.
           Control+H, Backspace       : Verwijder het teken links van de invoegpositie.
           Control+D, Fn+Backspace    : Verwijder het teken rechts van de invoegpositie.
           Control+K                  : Verwijder de tekst vanaf de invoegpositie tot het einde van de regel.
           Control+U                  : Verwijder de tekst vanaf de invoegpositie tot het begin van de regel.

        === TEKST SELECTEREN ===
           Control+Shift+A            : Selecteer alle tekst.
           Shift+↑, Fn+Shift+↑,
              Fn+Shift+←, Alt+Shift+↑ : Breid de selectie uit tot het begin van de regel.
           Shift+↓, Fn+Shift+↓,
              Fn+Shift+→, Alt+Shift+↓ : Breid de selectie uit tot het einde van de regel.
           Control+Shift+F, Shift+→   : Breid de selectie één teken naar rechts uit.
           Control+Shift+B, Shift+←   : Breid de selectie één teken naar links uit.
           Alt+Shift+F, Alt+Shift+→   : Breid de selectie uit tot het einde van het huidige woord. Druk opnieuw om uit te breiden tot het einde van het volgende woord.
           Alt+Shift+B, Alt+Shift+←   : Breid de selectie uit tot het begin van het huidige woord. Druk opnieuw om uit te breiden tot het begin van het volgende woord.
           Control+Shift+L            : Breid de selectie uit tot het midden van de tekst.
      TEXT
    }
  }.freeze
end
