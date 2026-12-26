# Changelog

## v0.16.0 - 2026-12-26

- **Standalone application:** Add self-contained Tebako v2 release packages for macOS, Linux, and Windows, including the Ruby runtime and GNU FriBidi library.
- **In-app updates:** Support update checks and installation for source and standalone installations. Verify packaged downloads with SHA-256 before replacement, preserve command-line arguments, and keep the active terminal session.
- **Installation and removal:** Add cross-platform installers with a choice between Ruby/Git and standalone installation. Keep personal data separate from application files, add platform launchers and terminal integration, and make uninstall cleanup ownership-aware while preserving user data by default.
- **Mouse navigation:** Improve hover transitions between the menu, Tree, Deck, and Verb table. Show the braille spinner when mouse navigation changes the active panel, including transitions involving command mode; correct the F10 focus-switch spinner.
- **Release automation:** Add multi-platform package builds, release manifest generation and upload, icon handling, and installer validation workflows.

## v0.14.4 - 2026-12-19

- **Verb meanings:** Add Cygnet as an offline verb-to-verb lookup source and retain Google Translate as the online option. Support filling empty meanings or replacing all meanings, share lookup services between CLI and TUI, and add sourced Russian-to-Dutch verb meanings.
- **Verb-table practice:** Correct Spot the Differences so it swaps two distinct conjugated forms between verbs without duplicating or losing either original form.
- **CLI and exports:** Improve choice prompts and cancellation, clarify verb-meaning lookup results, keep spinner output readable, and name exported archives after the source library.
- **Interface and reliability:** Improve the CLI dataset list and play the panel-switch sound for mouse navigation.

## v0.14.3 - 2026-12-18

- **Linux build and installation:** Use the SVG logo, document Bundler and native Ruby build dependencies, and ask which terminal to use when building (Ghostty by default). Correct the generated desktop launcher's command so the selected terminal starts SlovoKlad reliably.
- **Audio reliability:** Load native audio only when playback is requested, allowing SlovoKlad to start when the native extension is unavailable; document the Linux workaround and add regression coverage.
- **Popup interaction:** Make Enter and Escape hints clickable, including the help-screen footer, and refine their hit areas.
- **Verb-table practice:** Keep the source Study flag in sync when skipping a drill row, clear hover on keyboard navigation, and refine the settings control.
