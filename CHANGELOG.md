## v0.16.11 - 2027-01-01

- **Application branding:** Replace the app icon with the rounded theme-color panel and terminal prompt; align the CLI and TUI About descriptions.
- **Popup layout:** Center wrapped popup text and hints, keep the hint visible at the bottom, and preserve a blank line before it as the terminal is resized.
- **Keyboard layout indicator:** Fix macOS keyboard-layout detection and refresh the status-bar code more responsively.

## v0.16.10 - 2027-01-01

- **Table scrolling:** Improve large-table scrolling, clamp movement at the table boundaries, and discard queued trackpad inertia before unnecessary redraws. Keep hover highlighting disabled during scrolling until the pointer moves again.
- **Study navigation:** Refine keyboard navigation and input handling across the tree, table, and study workspaces.
- **Text styling:** Preserve combining-character and grapheme-cluster rendering when switching between regular and italic lettering.
- **Selection:** Improve selection state and visual feedback, including behavior when switching workspaces.
- **Interface polish:** Refine popup headers, selected-row indicators, and localized file line/byte feedback.

## v0.16.9 - 2026-12-31

- **Sound playback:** Resolve bundled sound files relative to the application, so playback does not depend on the current working directory.

## v0.16.8 - 2026-12-31

- **Installer prompts:** Default required dependency installation and the main uninstall confirmation to Yes; keep optional font removal opt-in.
- **Linux installation:** Clarify PATH activation instructions and allow an existing SlovoKlad desktop launcher to be updated safely.
- **Ghostty configuration:** Apply the SlovoKlad italic font settings and refresh only the managed settings block while preserving personal configuration.
- **Platform keybindings:** Keep macOS `super` bindings on macOS, but omit them from Linux and Windows Ghostty configurations.

## v0.16.7 - 2026-12-31

- **Panel navigation:** Play the switch sound only once and prevent the first click when entering the tree from also toggling a node.
- **Help navigation:** Add Left/Right, Vim, and Emacs key navigation between help topics.
- **File feedback:** Show localized line and byte statistics when opening files and use localized units in save confirmations.
- **Handwritten text:** Add F3 regular/italic switching for ASCII and Cyrillic text in the tree, Deck/Verbs tables, and study exercises; preserve Hebrew and Arabic rendering.
- **iTerm2 setup:** Document how to make the SlovoKlad profile the default profile.

## v0.16.6 - 2026-12-29

- **ASCII rendering and cursor reliability:** Complete the printable-ASCII layout geometry so typing, cursor movement, and caret positioning work correctly while bypassing native FriBidi for plain ASCII text.
- **Library tree sorting:** Reapply natural tree sorting after opening a library through the command-mode `open` command.

## v0.16.5 - 2026-12-29

- **Linux rendering reliability:** Bypass native FriBidi for plain printable ASCII text, avoiding a native-library crash on affected Linux systems while retaining FriBidi for non-ASCII and right-to-left text.
- **Linux executable builds:** Build the bundled FriBidi library for the generic x86-64 CPU baseline and allow the build to select an explicit FriBidi library.

## v0.16.4 - 2026-12-29

- **Linux notifications:** Play a bundled short beep for generic warning and error notifications through the existing audio manager; retain the terminal bell fallback and leave the explicit speech shortcut unchanged.
- **Linux clipboard setup:** Detect the active X11 or Wayland session and verify the corresponding clipboard commands during installation, including both `wl-copy` and `wl-paste` on Wayland.

## v0.16.3 - 2026-12-28

- **Study modes:** Standardize empty-selection prompts for Cards drill, Verbs drill, Quiz, Play Memory, Multiple Choice, and Two of a Kind, including Dutch translations.
- **Status-bar feedback:** Use warning markers for directive prompts and error markers for actual errors; remove redundant `Error:` text and capitalize the resulting messages.
- **Navigation and selection:** Keep Escape in the verb-table workspace and reset range-selection anchors when clearing selections.
- **Popup interaction:** Restore Credentials popup focus correctly and refine clickable Enter/Esc hint regions.
- **Drill interface:** Distinguish Cards drill and Verbs drill in window titles, status screens, and command help; use `cd` for Cards drill.

## v0.16.2 - 2026-12-28

- **Navigation feedback:** Restore the Braille spinner for panel changes made with F10, mouse clicks, and hover.
- **Spinner emphasis:** Keep the spinner at normal intensity while the menu bar is active and dim it while another panel is focused.
- **Verb-table navigation:** Restore hover focus transitions from the menu bar into command mode and the verb table while the verb table is displayed.

## v0.16.1 - 2026-12-27

- **Installer reliability:** Check for Git before installing source dependencies and detect/install the required libffi development packages across supported Linux distributions.
- **Ruby runtime consistency:** Pin the installer and launcher runtime to Ruby 4.0.10, while keeping the development toolchain on the latest available Ruby 4.0 patch release.
- **Testing:** Add installer validation and cross-platform smoke coverage for the updated setup paths.

## v0.16.0 - 2026-12-26

- **Standalone application:** Add self-contained Tebako v2 packages for macOS, Linux, and Windows, carrying the Ruby runtime and platform-specific FriBidi library.
- **Guided installers:** Add source and standalone installation modes to the macOS/Linux and Windows installers; preserve the newer source-install safety checks and make uninstallers remove only installer-managed launchers while keeping personal data.
- **Packaged updates:** Resolve the installed Tebako v2 package through `TEBAKO_PACKAGE_PATH`; retain HTTPS manifest validation, SHA-256 verification, and the existing platform-specific replacement/restart flow.
- **Build and release automation:** Add reproducible Tebako v2 build tooling, platform package validation, and guarded release publishing. Production update-feed uploads remain disabled until the v1-to-v2 migration and real update acceptance tests are proven.

# Changelog

## v0.15.1 - 2026-12-26

- **Russian startup branding:** Add the hidden `--ru-title` CLI switch to display the SlovoKlad title in Russian Cyrillic.
- **Startup animation:** Add a one-time mosaic animation that gradually reveals the pixel startup title.
- **FIGfont rendering:** Fix startup banner rendering for several bundled FIGfonts by ensuring parsed glyph rows use valid UTF-8 encoding.
- **Installer:** Make `main` the default branch used by the macOS/Linux source installer, while retaining the `SLOVOKLAD_BRANCH` override.
- **Testing:** Add and improve startup-font safety and regression tests.

## v0.15.0 - 2026-12-24

- **Cross-platform installation:** Add a Ruby source installer for macOS, Linux, and Windows, with platform-specific uninstall scripts.
- **Terminal integration:** Add Ghostty configuration support and an iTerm2 Dynamic Profile on macOS, plus support for installing required fonts and launchers.
- **Installer and uninstaller UX:** Improve status messages and platform-specific guidance; preserve personal data and existing personal terminal settings during uninstall. On macOS, back up the SlovoKlad iTerm2 profile before removal. System dependencies and Mise are retained.
- **Documentation:** Clarify that installation is optional and SlovoKlad can be run directly from a cloned repository.
- **Testing:** Manually test installation, uninstallation, and application startup on macOS and Linux. Windows PowerShell syntax checks and the automated uninstaller smoke test pass; manual Windows installer and uninstaller testing has not yet been performed. GitHub Actions smoke tests pass on Ubuntu and Windows.

## v0.14.6 - 2026-12-23

- **Arabic and right-to-left text:** Integrate native Arabic bidirectional handling and shaping in terminal text input. Preserve logical Unicode as the source of truth for editing, cursor movement, undo, and history.
- **Editing reliability:** Correct cursor restoration after editing Arabic diacritics and using Undo; add focused regression coverage.
- **Terminal compatibility:** Document font configuration for Ghostty and iTerm2, including Arabic Presentation Forms-A and Forms-B ranges required for shaped glyphs.
- **Maintenance:** Remove the unused Arabic image-rendering prototype from the active repository; the application renders Arabic as terminal text.

## v0.14.5 - 2026-12-22

- **In-app updates:** Add update support for source and packaged installations, use the configured update source for startup notices, and improve update prompts, result handling, error reporting, and diagnostic logging.
- **Safe source updates:** Detect modified source installations and explain when an automatic update cannot safely proceed.
- **Performance:** Cache parsed verb datasets, seed each verb table only once per session, and move operating-system keyboard-layout detection off the render thread. Layout checks now run asynchronously in the background.
- **Reliability:** Keep SlovoKlad responsive after update failures, cancellations, and input-handler errors; improve update-related messages and translations.
- **Branding and assets:** Refine the application logo and add PNG and Windows ICO logo assets.
- **Maintenance:** Remove the unvalidated executable build and executable-publishing workflows from the main branch. Executable packaging remains under development on a separate branch.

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
