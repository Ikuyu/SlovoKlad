# Changelog

## v0.14.3 - 2026-12-18

- **Linux build and installation:** Use the SVG logo, document Bundler and native Ruby build dependencies, and ask which terminal to use when building (Ghostty by default). Correct the generated desktop launcher's command so the selected terminal starts SlovoKlad reliably.
- **Audio reliability:** Load native audio only when playback is requested, allowing SlovoKlad to start when the native extension is unavailable; document the Linux workaround and add regression coverage.
- **Popup interaction:** Make Enter and Escape hints clickable, including the help-screen footer, and refine their hit areas.
- **Verb-table practice:** Keep the source Study flag in sync when skipping a drill row, clear hover on keyboard navigation, and refine the settings control.

## v0.14.2 - 2026-12-17

- **Verb-table practice:** Improve vertical navigation by skipping empty conjugation cells, add h/l and Ctrl+B/Ctrl+F navigation, and show the keyboard instruction in the exercise title bar. Clarify the verb-table shortcut in the title bar and refine bracket-key navigation.
- **Spot the Differences:** Add the `:sd` command-mode alias and document it in both English and Dutch help.
- **Mouse interaction:** Add hover feedback to Play Memory and Two of a Kind, clear hover when navigating with the keyboard, and keep Drill hover synchronized with keyboard cursor movement.
- **Exercise interaction:** Refine mouse hit testing and hover rendering, and improve keyboard and mouse focus behavior across the study exercises.

## v0.14.1 - 2026-12-17

- **Spot the Differences:** Refine choice selection and cursor behavior, show the current choice and RIGHT/WRONG feedback in the title, and play matching selection, correct and incorrect-answer sounds. Keep the Tab exclude hint visible and use the standard exclude sound when skipping a pair.
- **Exercise navigation:** Improve Tab/Backtab focus switching in the verb table, ignore bracket navigation there, and play the view-switch sound when moving between the tree and table with Enter or Shift+Enter.
- **Exercise completion and feedback:** Allow a mouse click to close completed exercises, including Spot the Differences, and show a WAIT status in Quiz and Multiple Choice answer titles.

## v0.14.0 - 2026-12-16

- **Spot the Differences:** Add a new verb-table exercise that compares two verbs with swapped conjugation forms. Select the incorrect form on both sides to check a pair, with difficulty levels, a countdown timer, progress and results screens.
- **Exercise interaction:** Add mouse selection, keyboard navigation (arrows, Vim and Emacs keys, Home/End and G), per-side cursor restoration, Tab to exclude a pair, and F2 editing of the current verb.

## v0.13.1 - 2026-12-15

- **CLI term import:** Add `--fill-and-import` to translate terms from a text file into a chosen target language and add them as new cards to an existing Deck. Existing cards are skipped and never modified; at least five unique terms are required.
- **CLI reporting:** Show how many terms already existed in the Deck and how many new cards received meanings, with separate counts for unavailable meanings and retryable failures.

## v0.13.0 - 2026-12-15

- **Generate Context:** Add online AI-assisted generation of example contexts from the tree context menu. A deck targets itself, a source targets all its decks, a subject targets all decks in its sources, and multi-selection combines the selected items without duplicates. One target-language prompt applies to the whole selection; the deck-table action and CLI remain available. Existing contexts are protected from accidental overwrites.
- **Service credentials:** Add secure local storage and validation for Cloudflare Workers AI credentials, plus configuration through the interface and CLI.
- **Verb tables:** Expand language-aware verb-table importing, dataset selection, and missing-meaning completion; add a verb-table context-menu action that detects the meaning language from five examples or prompts for a language code.
- **Verb practice:** Improve verb-table drill interactions, keyboard navigation, popup focus handling, and table selection.
- **CLI and reliability:** Improve command aliases, terminal input handling, translation provider configuration, and error recovery.
- **Testing:** Add automated coverage for context generation, language detection, credential validation, and verb-table workflows.

## v0.12.0 - 2026-12-14

- **Verb tables:** Add verb-table functionality for studying and practising verb conjugations.
- **Verb meanings:** Add online verb-meaning lookup and support for filling in missing verb meanings.
- **Study experience:** Improve study-session handling and related interactions.
- **Interface:** Improve statusbar messages, menu interaction, and Two of a Kind selection rendering.
- **Bug fixes:** Resolve several issues in study-session state handling and interface behaviour.

## v0.11.4 - 2026-12-10

- **Main-menu mouse interaction:** Make the first click select a menu header and the second click open its submenu when hover-focus is disabled.
- **Context menus:** Dim submenu parent items only while hovering submenu items, show persistent submenu indicators, and size menus using terminal display width.

## v0.11.3 - 2026-12-10

- **Command-line validation:** Validate library files supplied through the CLI and provide clearer JSON parsing errors.
- **Help popups:** Improve alignment of wrapped text in help popups.
- **Menu navigation:** Make mouse navigation follow the same selection behavior as keyboard navigation, including submenu navigation.
- **Windows launcher:** Add a Windows command launcher for starting SlovoKlad.
- **Repository maintenance:** Remove obsolete entries from `.gitignore`.

## v0.11.2

- **Library import and export:** Add CSV import/export support and improve handling of large or malformed library files and APKG archives.
- **Saving and settings:** Make settings saves atomic and improve safety when exporting files or printing temporary documents.
- **Themes:** Add parsing for custom terminal themes without evaluating theme content as Ruby code.
- **Text-to-speech:** Improve worker protocol limits, logging, engine configuration, and model-source handling; add Kokoro model-source support.
- **Search and navigation:** Improve search input, keyboard handling, status-bar updates, and saved-file line counting.
- **Testing:** Expand automated checks for library persistence, CSV, themes, TTS workers, and input safety across Windows, macOS, and Linux.

## v0.11.1

- **Library safety:** Validate the complete library hierarchy before replacing the active library and preserve the original file if saving fails.
- **Recovery feedback:** Report library loading failures and prevent ordinary saves from overwriting an unreadable source file.
- **Cross-platform saving:** Close flushed temporary files before atomic replacement for Windows compatibility.
- **Text-to-speech:** Allow persistent speech workers to carry their configured voice without requiring a separate `--speech-voice` option.
- **Testing:** Add persistence tests for replacement, failure cleanup, temporary-file placement, and Unicode/space-containing paths; run syntax checks and persistence tests on Windows, macOS, and Linux.

## v0.10.13

- **Speech synthesis:** Add support for persistent external speech workers, allowing neural TTS engines such as Silero to load once and stay ready between cards.
- **Speech playback:** Return synthesized WAV audio to SlovoKlad for playback through its native audio backend, and cleanly stop worker processes when the application exits.
- **Loading feedback:** Keep an informative status message visible while a persistent speech worker initializes, then clear it when the model is ready.
- **Terminal output:** Suppress stdout and stderr from external speech commands so their output does not interfere with the terminal interface.

## v0.10.12

- **Mouse pointer:** Reassert the native terminal mouse pointer during runtime, while respecting `--no-mouse`.
- **Tree and Table:** Improve context-menu dismissal, row selection and hover behavior. Add **Speak** to the Table context menu.
- **Audio settings:** Replace the Beeps setting with one **Sounds** setting for audio feedback. Add `sounds` command and `--no-sounds` startup option; preserve legacy saved preferences.
- **Status feedback:** Informational status messages are silent by default; warnings and errors beep by default. Explicit per-message overrides remain supported.
- **Menu bar:** Closing the Help submenu with a mouse click or Escape returns the selection to **SlovoKlad**. Closing the Help/About popup also restores focus to **SlovoKlad**.
- **Play Memory:** Incorrect pairs cross out both revealed cards and both corresponding headers.
- **Tree and Table context menus:** Improve focus handling, prevent accidental Table selection, and preserve selection/status indicators while menus are open.
- **Startup and navigation:** Improve startup focus behavior and keyboard handling.
