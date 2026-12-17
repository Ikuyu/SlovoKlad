# Changelog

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

- **Generate Context:** Add online AI-assisted generation of example contexts from the tree context menu. A deck targets itself, a source targets all its decks, a subject targets all decks in its sources, and multi-selection combines the selected items without duplicates. One target-language prompt applies to the whole selection; the deck-table action and CLI remain available. Existing contexts are protected from accidental overwriting.
