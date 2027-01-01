# SlovoKlad

<p align="center">
  <img src="assets/logo.svg?v=678228a1" alt="SlovoKlad logo" width="220">
</p>

<p align="center">
  A terminal-based workspace for building vocabulary and practising languages.
</p>

**SlovoKlad** (Russian: “word treasure”) is an interactive TUI dashboard and language-learning aid. Organise your vocabulary, choose how you want to practise, and decide for yourself when a word is learned. A flashcard is only marked as learned when you say it is.

## At a glance

- Organise vocabulary hierarchically in a tree and manage word lists in a table.
- Add, edit, search, replace, and select vocabulary items.
- Practise with several study modes: **Drill**, **Drill verbs**, **Spot the Differences**, **Quiz**, **Multiple Choice**, **Play Memory**, and **Two of a Kind**.
- Use text-to-speech (TTS) with system voices or a local speech engine.
- Work with right-to-left languages, including Arabic and Hebrew (see the limitations below).
- Use keyboard shortcuts, mouse interaction, and built-in help.

## Screenshots

<p align="center">
  <img src="screenshots/startup_screen.gif" alt="SlovoKlad startup screen" width="720">
</p>

<p align="center">
  <img src="screenshots/about.png" alt="SlovoKlad About screen" width="720">
</p>

## Quick start

### Installer

A guided installer is available for macOS/Linux (`install.sh`) and Windows (`install.ps1`). Run the installer using the commands below; they download the scripts directly from GitHub, so you do not need to clone the repository first. The installer offers two installation modes:

- **Ruby + Git (source):** installs Mise if needed, Ruby 4.0.10, and SlovoKlad's gems into a private `vendor/bundle` directory. It checks for native build tools and GNU FriBidi and offers to install missing dependencies.
- **Standalone executable:** downloads the platform-specific Tebako v2 release asset. It does not require Git, Ruby, Mise, or native build tools. This option is available once the corresponding standalone release assets have been published.

Both modes install the recommended Regular fonts (JetBrains Mono, Victor Mono, Bloxwap Mono Hebrew, and Bloxwap Mono Arabic) for the current user, create launchers, and keep personal data separate from program files. For non-interactive use, set `SLOVOKLAD_INSTALL_MODE=source` or `SLOVOKLAD_INSTALL_MODE=standalone` before running the installer.

**The installer is optional.** If you prefer to keep using SlovoKlad directly from the cloned repository folder, you do not need to run either the installer or the uninstaller. Follow the [manual setup and run instructions](#install-and-run) below instead. The installer is for users who want a separate, guided setup with launch shortcuts and a `slovoklad` command available from any working directory.

**Platform testing:** The existing Ruby/Git installation and uninstallation paths have been run manually on macOS and Linux. The new standalone installer paths are part of the Tebako v2 migration and still require manual acceptance on each target platform. On Windows, the scripts have syntax checks and the uninstaller has an automated smoke test; manual installation testing is still pending.

macOS / Linux:

```bash
curl -fL https://raw.githubusercontent.com/Ikuyu/SlovoKlad/main/install.sh -o install.sh
bash install.sh
```

Windows (PowerShell):

```powershell
Invoke-WebRequest https://raw.githubusercontent.com/Ikuyu/SlovoKlad/main/install.ps1 -OutFile install.ps1
.\install.ps1
```

During installation, choose the location for personal SlovoKlad data (default: `Documents/SlovoKlad`). The installer creates a terminal-based graphical shortcut and a `slovoklad` command for launching from any working directory. Personal data is kept separately from the program files.

SlovoKlad runs in **Ghostty** on Linux and Windows. On macOS, it runs in **Ghostty** or **iTerm2 3.7.3 or newer**. Other terminal emulators have not been tested and may not work with SlovoKlad.

See [the installation guide](INSTALL.md) for prerequisites, data-folder details, and terminal configuration, including the iTerm2 setting for saving lines to scrollback in alternate-screen mode.

### Standalone executable

SlovoKlad v0.16.0 adds self-contained Tebako v2 packages for macOS (ARM64 and Intel), Linux (x86-64 and ARM64), and Windows (x64). Each package includes the Ruby runtime, application gems, and the matching FriBidi native library; a separate Ruby installation is not required. After a standalone release is published, you can either select **Standalone executable** in the guided installer or download the asset matching your operating system and CPU architecture from [GitHub Releases](https://github.com/Ikuyu/SlovoKlad/releases).

### Uninstall

macOS / Linux:

```bash
curl -fL https://raw.githubusercontent.com/Ikuyu/SlovoKlad/main/uninstall.sh -o uninstall.sh
bash uninstall.sh
```

Windows (PowerShell):

```powershell
Invoke-WebRequest https://raw.githubusercontent.com/Ikuyu/SlovoKlad/main/uninstall.ps1 -OutFile uninstall.ps1
.\uninstall.ps1
```

The uninstallers remove SlovoKlad's program files, launchers, and only the fonts recorded as installed by the installer. They preserve your vocabulary/data folder and personal terminal settings. See [the installation guide](INSTALL.md) for details.

### Requirements

For a manual installation or development checkout, use Ruby **3.2 or newer**, GNU FriBidi, and the platform's native build tools. The project selects its Ruby version through `mise.toml` (`ruby = "4.0"`), which keeps development installs on the latest available Ruby 4.0 patch release. Ruby 3.2 is the minimum because user-supplied regular expressions use Ruby's built-in per-regex timeout support.

The guided installer checks for native build tools and GNU FriBidi and offers to install any missing dependencies. It also installs Mise and the configured Ruby version, so no system-wide Ruby or Bundler installation is required.

For a manual installation or development checkout, install the native build tools:

| Platform | Command |
|---|---|
| macOS | `xcode-select --install` |
| Fedora | `sudo dnf install gcc make pkgconf-pkg-config` |
| Debian / Ubuntu / Linux Mint / WSL | `sudo apt install build-essential pkg-config` |
| openSUSE Leap / Tumbleweed | `sudo zypper install gcc make pkg-config` |
| Arch Linux | `sudo pacman -S base-devel pkgconf` |
| Windows (MSYS2 MinGW 64-bit) | `pacman -S --needed base-devel mingw-w64-x86_64-toolchain` |

### GNU FriBidi

Install the GNU FriBidi library and development files for a manual installation:

| Platform | Command |
|---|---|
| macOS | `brew install fribidi` |
| Debian / Ubuntu | `sudo apt install libfribidi-dev` |
| Fedora | `sudo dnf install fribidi-devel` |
| openSUSE Leap / Tumbleweed | `sudo zypper install fribidi-devel` |
| Arch Linux | `sudo pacman -S fribidi` |
| Windows (MSYS2 MinGW 64-bit) | `pacman -S mingw-w64-x86_64-fribidi` |

On Windows, make sure `C:\msys64\mingw64\bin` is on `PATH` so Ruby can find `libfribidi-0.dll`.

Install [Mise](https://mise.jdx.dev) if it is not already installed. Mise reads the project's Ruby version from `mise.toml`; use `mise exec --` for project commands unless you have configured Mise shell activation.

### Install and run

```bash
git clone https://github.com/Ikuyu/SlovoKlad.git
cd SlovoKlad
mise install ruby@4.0
# If Bundler is unavailable: mise exec -- gem install bundler
mise exec -- bundle config set --local path vendor/bundle
mise exec -- bundle install
mise exec -- bundle exec ruby app.rb example
```

On Windows, run the same Mise-managed command from PowerShell:

```powershell
mise exec -- bundle exec ruby app.rb example
```

The included `example.json` provides sample vocabulary data. You can omit the `.json` extension when passing the filename.

## Terminal requirements

SlovoKlad is a terminal application built with Ratatui Ruby. It runs in **Ghostty** on Linux and Windows, and in **Ghostty** or **iTerm2 3.7.3 or newer** on macOS. Other terminal emulators, including the default macOS Terminal app, have not been tested and may not work with SlovoKlad.

The application has been tested with:

- [iTerm2](https://iterm2.com/)
- [Ghostty](https://ghostty.org/)

### macOS keyboard configuration

To use **Alt** shortcuts, configure the Option key to act as Meta:

- **Ghostty:** add `macos-option-as-alt = left` to `~/.config/ghostty/config`.
- **iTerm2:** on macOS, the guided installer always adds a dedicated **SlovoKlad** profile, even if iTerm2 is not installed or Ghostty is selected as the launch terminal. If you install iTerm2 later, the profile is ready to use. It includes the Option-key behavior, all SlovoKlad key mappings, and the font exceptions; when iTerm2 is selected, the macOS app launcher opens this profile. No separate keymap or font-exceptions file needs to be imported.

The complete profile is supplied as [`SlovoKlad.itermprofile.json`](SlovoKlad.itermprofile.json). For a manual installation, copy it into iTerm2's Dynamic Profiles folder:

```bash
mkdir -p "$HOME/Library/Application Support/iTerm2/DynamicProfiles"
cp SlovoKlad.itermprofile.json "$HOME/Library/Application Support/iTerm2/DynamicProfiles/com.ikuyu.slovoklad.json"
```

iTerm2 watches this folder and loads the profile automatically. The installer does not change your default profile.

After installation, open **iTerm2 → Settings → Profiles**, select **SlovoKlad**, and choose **Other Actions → Set as Default**. This makes the SlovoKlad profile the default for sessions you open directly in iTerm2. The **SlovoKlad.app** launcher already opens a window with this profile explicitly. Then quit iTerm2 completely and start it again for the default-profile change to take effect.

For iTerm2 mouse context menus and modifier-click selection, enable **Right click reported to apps, does not open menu** and **^-click reported to apps, does not open menu** under **Settings → Pointer → General**.

## Fonts and writing styles

For Hebrew and Cyrillic, handwritten letters can look different from their printed forms. SlovoKlad can switch between writing styles with **F3** (toggle handwritten lettering), provided the selected font supports the relevant characters.

For macOS, **Bloxwap Mono Hebrew** is the recommended Hebrew fallback when displaying Hebrew with niqqud. It is a monospaced font with Hebrew glyphs and OpenType mark positioning. In testing with SlovoKlad, its Hebrew text and niqqud rendered correctly in Ghostty and iTerm2. The longer Hebrew test also remained correctly positioned during and after resizing in Ghostty. Terminal and font versions may behave differently, so verify the result in your own setup.

Install **Bloxwap Mono Hebrew** separately (for example, with Font Book). The **Regular** style is sufficient for normal text.

**Bloxwap Mono Arabic** is the recommended font for displaying Arabic text in SlovoKlad. It is available from the [official Bloxwap Font download page](https://bloxwap.github.io/font/docs/installation/). Download `BloxwapMonoArabic.zip`, extract `BloxwapMonoArabic-Regular.ttf`, and install it for your user. The **Regular** style is sufficient; no additional font weights are required. The Arabic family also includes Latin, Greek, and Cyrillic characters.

The automatically installed **SlovoKlad** iTerm2 profile sets JetBrains Mono Regular as the regular font, Victor Mono Regular as the Non-ASCII font, and assigns the following Unicode ranges to the appropriate fallback fonts. For a manual installation, use the profile file described under [macOS keyboard configuration](#macos-keyboard-configuration).

The profile's font exceptions cover these Unicode ranges:

- Box Drawing and Block Elements: `U+2500`–`U+259F` — JetBrains Mono.
- Hebrew: `U+0590`–`U+05FF` — Bloxwap Mono Hebrew.
- Arabic: `U+0600`–`U+06FF`, `U+0750`–`U+077F`, `U+08A0`–`U+08FF`, `U+FB50`–`U+FDFF`, and `U+FE70`–`U+FEFF` — Bloxwap Mono Arabic.

The Hebrew exception is sufficient on its own: SlovoKlad displays Hebrew letters and niqqud using the Hebrew block (`U+0590`–`U+05FF`). It does not use the Hebrew Presentation Forms block (`U+FB1D`–`U+FB4F`) for its normal Hebrew text rendering, so no separate Hebrew Presentation Forms exception is needed.

The Arabic exceptions cover the base Arabic block, Arabic Supplement, Arabic Extended-A, and the two Arabic Presentation Forms blocks. The base block contains the Persian-specific letters as well as Arabic letters and combining marks; the supplementary blocks provide additional Arabic-script characters, while the Presentation Forms blocks contain shaped letter forms. Assign all five ranges to **Bloxwap Mono Arabic** so Arabic and Persian text use the same font for their letters, shaped forms, and combining marks. Bloxwap Mono Arabic includes Persian-script coverage, so a separate Persian font is not required. These exceptions keep Victor Mono as the general Non-ASCII font while assigning Bloxwap to Hebrew and Arabic-script text. Restart iTerm2 after changing the font configuration.

On macOS, install JetBrains Mono and Victor Mono with Homebrew:

```bash
brew install --cask font-victor-mono
brew install --cask font-jetbrains-mono
```

For Ghostty, see the repository's [configuration example](ghostty-config.txt), which includes the recommended font fallback settings. Font rendering can vary by terminal, operating system, and installed font version.

## Right-to-left text

SlovoKlad manages the terminal's bidirectional-text mode itself; the RTL setting in iTerm2 does not need to be enabled for the application's own handling. Arabic rendering has been reported to work in the tested iTerm2 and Ghostty setups without an additional manual Arabic-shaping step. Rendering and editing behavior can still vary, especially in mixed-direction text; see [Known limitations](#known-limitations).

## Known limitations

- Hebrew niqqud rendering depends on terminal font fallback. On macOS, assigning Hebrew characters to **Bloxwap Mono Hebrew** has produced correct rendering in the tested Ghostty and iTerm2 setups. The underlying combining-mark issue reported in [Ratatui issue #2855](https://github.com/ratatui/ratatui/issues/2855) remains relevant to other fonts and terminal configurations; the font fallback is a tested workaround, not a Ratatui fix.
- In mixed bidirectional (Bidi) text, navigation, selection, and editing may not yet work reliably in all cases.

## Additional terminal configuration

The SlovoKlad iTerm2 profile automatically turns off **Save lines to scrollback in alternate screen mode**. This profile setting is included in the Dynamic Profile and applies whenever you use SlovoKlad.

The repository's [Ghostty configuration example](ghostty-config.txt) contains additional SlovoKlad-related settings and key bindings. Review it before copying it into `~/.config/ghostty/config`, because it also contains personal appearance settings such as theme, background, and font size.

## Keyboard shortcuts

The following shortcuts are available while editing text fields. Some key combinations depend on your terminal emulator and keyboard configuration.

### Editing

| Shortcut | Action |
|---|---|
| `Control+X` | Cut the selected text and copy it to the system clipboard. |
| `Control+Y`, `Control+Shift+Z` | Redo. `Control+Shift+Z` is not supported by every terminal. |
| `Control+Z` | Undo. |
| `Control+T` | Swap the character behind the insertion point with the character in front of it. |

### Navigation

| Shortcut | Action |
|---|---|
| `Control+F`, `→` | Move one character forwards. |
| `Control+B`, `←` | Move one character backwards. |
| `Fn+↑`, `Fn+←`, `Alt+↑`, `Control+A` | Move to the beginning of the line. |
| `Fn+↓`, `Fn+→`, `Alt+↓`, `Control+E` | Move to the end of the line. |
| `Alt+F`, `Alt+←` | Move to the beginning of the previous word. |
| `Alt+B`, `Alt+→` | Move to the end of the next word. |
| `Control+L` | Centre the insertion point in the text. |
| `Tab`, `Control+P` | Move to the next input field. |
| `Backtab`, `Control+N` | Move to the previous input field. |

### Removing text

| Shortcut | Action |
|---|---|
| `Control+W`, `Alt+Backspace` | Delete the word to the left of the insertion point. |
| `Alt+D`, `Fn+Alt+Backspace` | Delete the word to the right of the insertion point. |
| `Control+H`, `Backspace` | Delete the character to the left of the insertion point. |
| `Control+D`, `Fn+Backspace` | Delete the character to the right of the insertion point. |
| `Control+K` | Delete text from the insertion point to the end of the line. |
| `Control+U` | Delete text from the insertion point to the beginning of the line. |

### Selecting text

| Shortcut | Action |
|---|---|
| `Control+Shift+A` | Select all text. |
| `Shift+↑`, `Fn+Shift+↑`, `Fn+Shift+←`, `Alt+Shift+↑` | Extend the selection to the beginning of the line. |
| `Shift+↓`, `Fn+Shift+↓`, `Fn+Shift+→`, `Alt+Shift+↓` | Extend the selection to the end of the line. |
| `Control+Shift+F`, `Shift+→` | Extend the selection one character to the right. |
| `Control+Shift+B`, `Shift+←` | Extend the selection one character to the left. |
| `Alt+Shift+F`, `Alt+Shift+→` | Extend the selection to the end of the current word; press again to include the next word. |
| `Alt+Shift+B`, `Alt+Shift+←` | Extend the selection to the beginning of the current word; press again to include the previous word. |
| `Control+Shift+L` | Extend the selection to the centre of the text. |

## Mouse interaction

In iTerm2, enable **Right click reported to apps, does not open menu** and **^-click reported to apps, does not open menu** under **Settings → Pointer → General**. This allows SlovoKlad to receive these clicks instead of having iTerm2 consume them.

- **Right-click** opens the SlovoKlad context menu.
- **Ctrl+left-click** adds or removes individual items from the tree selection.
- **Shift+left-click** selects a contiguous range of tree items. The terminal must forward Shift-click events to the application.
- In **Drill**, **Quiz**, **Multiple Choice**, and **Two of a Kind**, **middle-click** performs the same action as pressing **Tab**.

On macOS, some trackpads and mice do not provide a middle-click gesture. The third-party [MiddleClick](https://github.com/artginzburg/MiddleClick) utility can map a gesture to a middle-click.

## Study modes and guides

| Mode | Guide |
|---|---|
| Drill | [Drill guide](docs/DRILL.md) |
| Drill verbs | [Verb Table Drill guide](docs/VERB_TABLE_DRILL.md) |
| Spot the Differences | [Spot the Differences guide](docs/SPOT_THE_DIFFERENCES.md) |
| Quiz | [Quiz guide](docs/QUIZ.md) |
| Multiple Choice | [Multiple Choice guide](docs/MULTIPLE_CHOICE.md) |
| Play Memory | [Play Memory guide](docs/PLAY_MEMORY.md) |
| Two of a Kind | [Two of a Kind guide](docs/TWO_OF_A_KIND.md) |

Press **?** in the application to open built-in help. During a study session, **?** opens help for that session without interrupting it.

## Text-to-speech

SlovoKlad can pronounce terms using a configurable speech command and voice. Speech engines are optional: SlovoKlad does not bundle speech models or require a particular TTS runtime.

The speech command is launched directly by SlovoKlad, without invoking Bash or another shell. Use an executable followed by its arguments; shell features such as pipes, redirects, and variable expansion are not supported. Quote arguments containing spaces. SlovoKlad parses the configured command once, then substitutes `{text}`, `{voice}`, and `{lang}` inside the individual arguments. The spoken text is therefore passed as argument data, not parsed as command syntax. On Windows, forward slashes can be used in executable paths to avoid shell-style backslash escaping.

For traditional system commands such as macOS `say` or Linux `espeak`, provide both the `{text}` and `{voice}` placeholders. Custom local engines only need the `{text}` placeholder.

Examples:

```bash
# macOS
bundle exec ruby app.rb --speech-command 'say -v {voice} {text}' --speech-voice 'Milena' languages.json

# Linux
bundle exec ruby app.rb --speech-command 'espeak -v {voice} "{text}"' --speech-voice 'ru' languages.json
```

### Managed speech engines

The `bin/slovoklad-tts` utility installs and manages the supported local speech engines. It creates isolated Python environments and stores them outside the repository. You do not need to install their Python packages, runtimes, or voice models manually.

Run the utility from the project directory. On **macOS and Linux**:

```bash
./bin/slovoklad-tts help
./bin/slovoklad-tts list
./bin/slovoklad-tts install silero
./bin/slovoklad-tts installed
```

On **Windows**, invoke the Ruby script through Ruby:

```powershell
ruby bin/slovoklad-tts help
ruby bin/slovoklad-tts list
ruby bin/slovoklad-tts install silero
ruby bin/slovoklad-tts installed
```

Use `./bin/slovoklad-tts help` (or `ruby bin/slovoklad-tts help` on Windows) for the complete command list and options. The utility guides you through selecting languages and voices. Use its `voices`, `voice`, `languages`, and `language` commands to inspect or change the selections, and `uninstall` to remove a managed engine.

After installing an engine, ask the utility for the SlovoKlad speech command:

```bash
TTS_COMMAND="$(./bin/slovoklad-tts command silero)"
bundle exec ruby app.rb --speech-command "$TTS_COMMAND" --speech-voice xenia --speech-lang ru languages.json
```

In PowerShell, capture the command in a variable:

```powershell
$TTS_COMMAND = ruby bin/slovoklad-tts command silero
bundle exec ruby app.rb --speech-command "$TTS_COMMAND" --speech-voice xenia --speech-lang ru languages.json
```

Replace the engine name, voice, and language with the values for the engine you installed. The `command` subcommand prints the configured command for the selected engine; pass it to SlovoKlad with `--speech-command`.

The catalogue currently includes:

- **Silero** — neural Russian speech using the `v5_6_ru` model. Available voices: `aidar`, `baya`, `kseniya`, `xenia`, and `eugene`.
- **Piper** — neural speech with downloadable ONNX voice models and a broad language catalogue. The Piper runtime package is GPL-3.0-or-later; individual voice models have their own licenses, so review the model card before use.
- **Kokoro** — Kokoro-82M language variants for American and British English, Spanish, French, Hindi, Italian, Brazilian Portuguese, Japanese, and Mandarin Chinese. The official model does not include Russian. Spanish, French, Hindi, Italian, and Portuguese require eSpeak NG to be installed separately and available on `PATH`; the utility explains this prerequisite.

The three catalogue entries are supported integration targets, not an exclusive list. You can also configure another compatible speech program or your own persistent worker with `--speech-command`.

**Silero security note:** Installing Silero downloads its model package separately from the Python source. The model uses PyTorch's `torch.package` format, whose `PackageImporter.load_pickle` mechanism can load and execute Python code bundled in that package. PyTorch explicitly advises loading only packages from sources you trust. SlovoKlad does not currently verify the downloaded Silero model package against an independently published cryptographic checksum. Install Silero only if you trust the upstream model publisher and download source. Pinning the upstream Git repository revision does not, by itself, verify the separately downloaded model file.

### Custom persistent workers

Persistent speech workers are supported for neural engines that benefit from keeping a model loaded between cards. A worker communicates with SlovoKlad over JSON lines and returns synthesized WAV audio; it can be implemented in the runtime required by the engine (for example, Python). SlovoKlad starts and stops the worker.

For a custom persistent worker, SlovoKlad writes one JSON request per line:

```json
{"text":"Привет, мир"}
```

The worker responds with one JSON object per line. It may first announce that model loading has finished:

```json
{"ready":true}
```

It then returns the synthesized WAV data as base64:

```json
{"ok":true,"audio_wav_base64":"..."}
```

A worker may omit the readiness message if it does not need a separate model-loading phase.

## Verb-table data sources

The curated initial verb lists are staged in `data/verb_tables/initial/`:

- **English:** 109 common irregular verbs.
- **German:** 133 common strong, mixed, modal, and irregular verbs.
- **French:** 100 common verbs, with Présent (je) and Participe passé.
- **Spanish:** 109 common verbs, with Presente (yo), Pretérito indefinido (yo), and Participio.
- **Italian:** 100 common verbs, with Presente (io) and Participio passato.
- **Russian:** 110 common verbs, with aspect, first-person singular present or future, and four past-tense forms.
- **Hebrew:** 85 common Modern Hebrew verbs, with present and past masculine/feminine singular forms and first-person singular future.

The lists are compact learner references, not exhaustive dictionaries. The bundled starter datasets now target Dutch; existing English meanings are retained in `meanings.en` where available. Japanese (`ja`) and Portuguese (`pt`) are also available as verb-table languages for user-created tables, with language-specific form fields; they do not yet have bundled starter datasets. Their meanings must currently be added manually. Each dataset records its sources and per-verb provenance. See
[the verb-table dataset notes](data/verb_tables/initial/README.md) for attribution and licensing details.

The bundled datasets are imported locally. Missing target-language verb
meanings can be filled for an existing library with `--fill-verb-meanings LANG`.
Here, `LANG` is the target language code (for example, `nl`); the source
language is read from each verb table. In the TUI, each Fill meanings action first asks for a target language code and validates it, then asks for the route (1 = Cygnet, 2 = Google Translate). These numbered choices and the y/n download question use the same single-key status-bar interaction as other SlovoKlad prompts; only the language code is typed and confirmed with Enter. If the Cygnet database is missing, SlovoKlad asks before downloading it (about 90 MB compressed). Declining the download uses Google Translate for that action only. The choice is asked again on the next action. The CLI receives the target language as the LANG argument and uses the same lookup service. You then choose whether to fill empty meaning fields only (preserving existing meanings) or fetch all meanings again. The latter requires a y/n confirmation because it replaces existing meanings in the selected target language, including manually entered meanings, and sends every lookup directly to the selected route (without using the curated pair-data shortcut). If a lookup returns no replacement, the old meaning is retained. This choice is made for every action.

To translate a list of general terms and import them into an existing Deck,
use `--fill-and-import INDEX TERMS_FILE --language LANG LIBRARY_FILE`.
The text file must contain at least five terms, with one term per line.
The `--language LANG` option specifies the target language. Existing cards
with meanings are preserved; cards with empty meanings can be filled.
The command sends uncached exact source forms to Google's unofficial public
Translate endpoint in batches of up to 50 forms per source/target-language pair
(using repeated `q` parameters), then falls back to the anonymous MyMemory API
if Google is temporarily unavailable or rate-limited. Single remaining forms
use the single-text endpoint. Both providers use the same local cache and the
same language-neutral validation pipeline. Candidates are checked against
Wikidata Lexemes first, then Wiktionary's language-neutral verb entries. If a translation is an inflected verb form,
Wiktionary's explicit verb form-of templates are used to find its lemma, which
is then checked by Wikidata or Wiktionary as a verb. One positive dictionary
confirmation is sufficient. Only confirmed verb lemmas
are saved; uncertain candidates remain unfilled. Existing meanings are preserved by
default; the explicit fetch-all action can replace them.
Translations and positive lexical checks are cached under
`~/.cache/slovoklad/verb_meanings.json`.
Google's consumer endpoints are undocumented and may rate-limit or change without
notice. Batch requests reduce the number of HTTP calls; they do not guarantee
availability or bypass provider limits. MyMemory has a limited anonymous daily quota, which may also be exhausted.
The fallback improves resilience but does not make translation unlimited or
guarantee that a provider is always available. Wikidata and Wiktionary do not have complete or uniform coverage. A valid word
may remain unconfirmed when neither source contains a matching entry.

The lists are not imported automatically. To explicitly replace the verb tables
in an existing library, run:

```bash
bundle exec ruby app.rb --import-verb-tables path/to/library.json
```

The command asks for confirmation before rebuilding every verb table. Verbs you
added yourself and manual changes to conjugated forms are lost, but existing
meanings for verbs with matching infinitives are retained. Other library
vocabulary is preserved. You can optionally select a dataset language with
`--language LANG`; if omitted, English (`en`) is used. To remove all verb
tables while preserving the rest of the library, use `--reset-verb-tables`;
this requires explicit confirmation. The library filename can appear before
or after the options.

## Verb table meanings

To fill missing meanings in an existing library, run:

```bash
bundle exec ruby app.rb --fill-verb-meanings nl path/to/library.json
```

Replace `nl` with the desired target language code. Source language is read
from each verb table. Existing meanings are preserved. The command uses Google's unofficial Translate endpoint first and the anonymous
MyMemory API as a fallback, without API keys. It sends the exact stored source
form and validates all provider results through the same language-neutral
Wikidata/Wiktionary lemma pipeline. Explicitly marked inflected forms may be
resolved to their canonical lemma and revalidated.
Confirmed lemmas are saved with source attribution; uncertain candidates are not saved. The local cache avoids repeating completed translation and
validation requests.

Neither translation provider nor the lexical sources guarantee complete coverage.
Google may rate-limit its unofficial endpoint, and MyMemory's anonymous daily
quota may be exhausted. Wikidata or Wiktionary may also lack a matching entry
for an otherwise valid verb. In either case, the command leaves the
meaning blank rather than guessing. Network failures are reported without
discarding existing meanings.

## Updating development tools and dependencies

For a development checkout using Homebrew and Mise, the following commands update the local toolchain and Ruby dependencies:

```bash
brew update
brew upgrade mise fribidi
mise upgrade
bundle update --bundler
bundle update
bundle install
```

Be aware that `bundle update` may update dependency versions within the constraints in the Gemfile and change the lockfile. Review the resulting changes before committing them.

## License

See [LICENSE](LICENSE).
