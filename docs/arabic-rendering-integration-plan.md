# Arabic text shaping

## Status

**Text-based Arabic shaping is implemented and has passed focused automated and manual validation.** The active implementation uses FriBidi and Unicode presentation forms. It does not render text as an image.

## Active rendering path

- The original logical Unicode string remains the source of truth for editing, cursor positions, selection, and history.
- FriBidi determines bidirectional visual order and maintains the visual-to-logical codepoint mapping.
- FriBidi Arabic joining/shaping converts Arabic and Persian letters to Unicode presentation forms before visual-order projection.
- Shaping uses presentation forms only; mandatory ligatures are disabled so the mapping remains one input codepoint to one output codepoint.
- Arabic combining marks remain in the logical text. Hebrew and Latin characters are not passed through Arabic shaping; FriBidi handles their bidirectional ordering.
- The terminal renders the resulting Unicode text. There is no Kitty image overlay in the application.

## Validation completed

The maintainer confirmed the following in both Ghostty and iTerm2:

- Arabic letters join and display as text.
- The visible cursor is correctly restored after deleting an Arabic combining mark and pressing Undo.
- The text-first path behaves correctly in the tested Arabic editing scenario.

The focused test file `test/arabic_text_shaping_test.rb` was run by the maintainer:

```text
8 runs, 77 assertions, 0 failures, 0 errors, 0 skips
```

The tests cover Arabic presentation-form shaping, combining marks, unchanged non-Arabic text, mixed Arabic/Hebrew/Latin text, Persian letters, preservation of logical source text and codepoint count, grapheme-safe visual caret stops, and Undo/cursor restoration.

## Remaining checks

- The maintainer ran the complete `test/*_test.rb` loop on the experiment branch. All 48 test files passed, including the Arabic shaping, undo/redo, focus navigation, and terminal image renderer tests. Each file was run independently with `ruby -rminitest/mock -Itest`; this is not a claim that a separate CI workflow passed.
- Manual terminal validation in Ghostty and iTerm2 was previously confirmed by the maintainer: Arabic is rendered as connected Unicode text, and the visible cursor is restored correctly after deleting a combining mark and pressing Undo.
- Keep the unused HarfBuzz/FreeType raster renderer and Kitty image prototype files out of the active application path. They are historical experiments and can be removed in a separate cleanup after checking for any remaining references and test dependencies.
- Extend script-specific shaping only when a concrete language or rendering case requires it. Do not route Hebrew or Latin through the Arabic shaping function.

## Historical experiments

Earlier iterations investigated HarfBuzz/FreeType rasterization and the Kitty Graphics Protocol. Those experiments are not the chosen implementation. The editor now uses native terminal text with FriBidi Arabic presentation-form shaping; image-based rendering is deliberately not part of the application.
