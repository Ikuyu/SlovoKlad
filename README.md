# SlovoKlad

<p align="center">
  <img src="assets/logo.svg" alt="SlovoKlad logo" width="220">
</p>

<p align="center">
  A terminal-based workspace for building vocabulary and practising languages.
</p>

**SlovoKlad** (Russian: “word treasure”) is an interactive TUI dashboard and language-learning aid. Organise your vocabulary, choose how you want to practise, and decide for yourself when a word is learned. A flashcard is only marked as learned when you say it is.

## At a glance

- Organise and maintain vocabulary in a tree or table.
- Add, edit, search, replace, and select vocabulary items.
- Practise with several study modes: **Drill**, **Quiz**, **Multiple Choice**, **Play Memory**, and **Two of a Kind**.
- Use text-to-speech (TTS) with system voices or a local speech engine.
- Work with right-to-left languages, including Arabic and Hebrew (see the limitations below).
- Use keyboard shortcuts, mouse interaction, and built-in contextual help.

## Screenshots

<p align="center">
  <img src="screenshots/startup_screen.gif" alt="SlovoKlad startup screen" width="720">
</p>

<p align="center">
  <img src="screenshots/about.png" alt="SlovoKlad About screen" width="720">
</p>

## Quick start

### Requirements

SlovoKlad requires Ruby, Bundler, Mise, and GNU FriBidi.

Install FriBidi for your platform:

| Platform | Command |
|---|---|
| macOS | `brew install fribidi` |
| Debian / Ubuntu | `sudo apt install libfribidi0` |
| Fedora | `sudo dnf install fribidi` |
| Arch Linux | `sudo pacman -S fribidi` |
| Windows (MSYS2 MinGW 64-bit) | `pacman -S mingw-w64-x86_64-fribidi` |

On Windows, make sure `C:\msys64\mingw64\bin` is on `PATH` so Ruby can find the FriBidi DLL.

Install [Mise](https://mise.jdx.dev). It automatically selects the Ruby version configured for the project when you enter its directory.

### Install and run

```bash
git clone https://github.com/Ikuyu/SlovoKlad.git
cd SlovoKlad
bundle install
bundle exec ruby app.rb example
```

The included `example.json` provides sample vocabulary data. You can omit the `.json` extension when passing the filename.

## Terminal requirements

SlovoKlad is a terminal application built with Ratatui Ruby. It requires a modern terminal emulator and **does not run correctly in the default macOS Terminal app**.

The application has been tested with:

- [iTerm2](https://iterm2.com/)
- [Ghostty](https://ghostty.org/)

### macOS keyboard configuration

To use **Alt** shortcuts, configure the Option key to act as Meta:

- **Ghostty:** add `macos-option-as-alt = left` to `~/.config/ghostty/config`.
- **iTerm2:** open **Settings → Profiles → Keys** and set **Left Option Key** to **Esc+**.

The repository includes [an iTerm2 keymap](SlovoKlad.itermkeymap) and a [Ghostty configuration example](ghostty-config.txt).

In iTerm2, import the keymap from **Settings → Profiles → Keys → Key Mappings → Presets → Import** and select `SlovoKlad.itermkeymap`. SlovoKlad uses **Alt+1** through **Alt+5** to start study sessions. iTerm2 normally reserves **Command+1** through **Command+5** for switching tabs; the supplied keymap maps those combinations to the corresponding application shortcuts instead. This means those Command-number combinations will no longer switch tabs in a profile using the imported keymap.

For iTerm2 mouse context menus and modifier-click selection, enable **Right click reported to apps, does not open menu** and **^-click reported to apps, does not open menu** under **Settings → Pointer → General**.

## Study modes and guides

| Mode | Guide |
|---|---|
| Drill | [Drill guide](docs/DRILL.md) |
| Quiz | [Quiz guide](docs/QUIZ.md) |
| Multiple Choice | [Multiple Choice guide](docs/MULTIPLE_CHOICE.md) |
| Play Memory | [Play Memory guide](docs/PLAY_MEMORY.md) |
| Two of a Kind | [Two of a Kind guide](docs/TWO_OF_A_KIND.md) |

Press **?** in the application to open built-in help. During a study session, **?** opens help for that session without interrupting it.

## Text-to-speech

SlovoKlad can pronounce terms using a configurable speech command and voice. Speech engines are optional: SlovoKlad does not bundle speech models or require a particular TTS runtime.

The speech command is launched directly by SlovoKlad, without invoking Bash or another shell. Use an executable followed by its arguments; shell features such as pipes, redirects, and variable expansion are not supported. Quote arguments containing spaces. SlovoKlad parses the configured command once, then substitutes `{text}`, `{voice}`, and `{lang}` inside the individual arguments. The spoken text is therefore passed as argument data, not parsed as command syntax. On Windows, forward slashes can be used in executable paths to avoid shell-style backslash escaping.

For traditional system commands such as macOS `say` or Linux `espeak`, provide both the `{text}` and `{voice}` placeholders. Custom local engines such as Piper only need the `{text}` placeholder.

Examples:

```bash
# macOS
bundle exec ruby app.rb --speech-command 'say -v {voice} {text}' --speech-voice 'Milena' languages.json

# Linux
bundle exec ruby app.rb --speech-command 'espeak -v {voice} "{text}"' --speech-voice 'ru' languages.json
```

A local offline engine such as [Piper](https://github.com/rhasspy/piper) can also be used by configuring `--speech-command` to pass the text to Piper and play its generated audio.

Persistent speech workers are also supported for neural engines that benefit from keeping a model loaded between cards. A persistent worker communicates with SlovoKlad over JSON lines and returns synthesized WAV audio; the worker can be implemented in the runtime required by the engine (for example, Python). The worker is started and stopped by SlovoKlad.

For a custom persistent worker, SlovoKlad writes one JSON request per line, with the text to pronounce:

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

### Optional TTS engine utility

The `slovoklad-tts` command is an **optional helper**, not a requirement for SlovoKlad's speech feature. SlovoKlad can use any compatible speech program or a custom persistent worker configured with `--speech-command`. An engine does not have to be listed here.

The built-in catalogue currently lists three local TTS integrations:

- **Piper** — Python package with ONNX voice models.
- **Silero** — Python and PyTorch.
- **Kokoro** — Python runtime.

Run the helper from the project directory. On **macOS and Linux**, scripts in `bin/` are executable directly:

```bash
./bin/slovoklad-tts help
./bin/slovoklad-tts list
./bin/slovoklad-tts installed
./bin/slovoklad-tts where
```

On **Windows**, run the Ruby script through Ruby:

```powershell
ruby bin/slovoklad-tts help
ruby bin/slovoklad-tts list
ruby bin/slovoklad-tts installed
ruby bin/slovoklad-tts where
```

The executable permission is stored in Git, so on macOS and Linux it is retained after cloning the repository. No `chmod` step is normally needed.

When using **PowerShell** to capture the generated speech command, use a PowerShell variable rather than Bash command substitution. For example, for Silero:

```powershell
$TTS_COMMAND = ruby bin/slovoklad-tts command silero
bundle exec ruby app.rb --speech-command "$TTS_COMMAND" --speech-voice xenia --speech-lang ru languages.json
```

Replace the engine name, voice, and language with the values for the engine you installed.


The installers create isolated Python environments outside the repository. If a compatible Python interpreter is missing, the utility explains how to install the required version for your operating system and how to select it with `--python`.

### Install Piper

Piper is installed from the current OHF-Voice Piper project (https://github.com/OHF-Voice/piper1-gpl) using the piper-tts Python package. The installer creates an isolated environment outside the repository and downloads the selected ONNX voice model and its configuration. Piper's runtime package is GPL-3.0-or-later; individual voice models have their own licenses, so review the model card before using a voice.

```bash
ruby bin/slovoklad-tts install piper
```

The installer retrieves Piper's voice catalogue, then asks you to choose a language and a voice from that language. There is no single language default. For non-interactive installation, specify a voice explicitly:

```bash
ruby bin/slovoklad-tts install piper --voice en_US-lessac-medium
```

Or, for example, choose a Russian voice:

```bash
ruby bin/slovoklad-tts install piper --voice ru_RU-irina-medium
```

List voices already installed locally (this works offline), or browse the downloadable catalogue. Omitting the language lists all available voices; a language code filters the list:

```bash
ruby bin/slovoklad-tts voices piper
ruby bin/slovoklad-tts available piper
ruby bin/slovoklad-tts available piper ru_RU
ruby bin/slovoklad-tts available piper en_US
```

The catalogue marks downloaded voices and the current default.

Download additional voices into the managed installation and select one of the downloaded voices as the default:

```bash
ruby bin/slovoklad-tts download piper ru_RU-ruslan-medium
ruby bin/slovoklad-tts voice piper ru_RU-ruslan-medium
ruby bin/slovoklad-tts voice piper
```

The generated command uses the selected ONNX model and keeps it loaded between cards:

```bash
ruby bin/slovoklad-tts command piper
```

Use the printed value as --speech-command. Set --speech-voice and --speech-lang separately when starting SlovoKlad, for example:

```bash
TTS_COMMAND="$(ruby bin/slovoklad-tts command piper)"
bundle exec ruby app.rb --speech-command "$TTS_COMMAND" --speech-voice en_US-lessac-medium --speech-lang en languages.json
```

To remove the managed Piper environment and downloaded voice models:

```bash
ruby bin/slovoklad-tts uninstall piper
```

### Install Silero

The Silero installer requires an installed Python 3 interpreter and an internet connection. The installer creates an isolated virtual environment outside the Git repository, installs PyTorch and the audio dependencies, downloads the Silero Russian v5.6 model, and copies the persistent worker into the managed engine directory.

```bash
ruby bin/slovoklad-tts install silero
```

If Python is not found automatically, specify its executable:

```bash
ruby bin/slovoklad-tts install silero --python /path/to/python3
```

On Windows, you can for example use:

```powershell
ruby bin/slovoklad-tts install silero --python python
```

During installation, the utility lists the available Russian voices and asks which one should be the default. Press Enter to accept `xenia`, or provide a voice with `--voice`, for example `--voice baya`. The selected voice is saved in the managed engine configuration outside the repository.

After installation, inspect and change the voice with:

```bash
ruby bin/slovoklad-tts voices silero
ruby bin/slovoklad-tts voice silero
ruby bin/slovoklad-tts voice silero baya
```

The first command lists available voices and marks the default. The second displays the current default; the third changes it. The generated speech command always uses the saved default voice.

After installation, run:

```bash
ruby bin/slovoklad-tts command silero
```

This command prints **only the value for SlovoKlad's `--speech-command` option**. It is not a complete SlovoKlad command. Copy the printed `persistent:...` value and use it as the argument to `--speech-command` when starting SlovoKlad.

For convenience, you can capture the printed value in a shell variable and pass it directly:

```bash
TTS_COMMAND="$(ruby bin/slovoklad-tts command silero)"
bundle exec ruby app.rb --speech-command "$TTS_COMMAND" --speech-voice xenia --speech-lang ru languages.json
```

The generated value already contains the managed Python interpreter and worker paths. Keep `--speech-voice` and `--speech-lang` as separate SlovoKlad options.

The managed Silero integration currently supports Russian only, using the `v5_6_ru` model. Its voices are `aidar`, `baya`, `kseniya`, `xenia`, and `eugene`. You can change the default at any time with `ruby bin/slovoklad-tts voice silero VOICE`; run `voices silero` to see the available names. The `command silero` output follows the saved selection automatically.

To remove the managed Silero installation:

```bash
ruby bin/slovoklad-tts uninstall silero
```

The command asks for confirmation. Add `--yes` to skip the prompt. It removes the managed virtual environment and worker, plus the cached Silero repository and Russian v5.6 model file from Torch Hub. It leaves the shared Python package download cache and unrelated Torch models untouched. You can run the command again to clean up Silero model files even if the managed installation has already been removed.

### Install Kokoro

Kokoro's official Kokoro-82M release provides nine language variants: American and British English, Spanish, French, Hindi, Italian, Brazilian Portuguese, Japanese, and Mandarin Chinese. The installer lets you choose the language code and a matching voice. Japanese and Chinese support packages are installed in the isolated environment. Spanish, French, Hindi, Italian, and Portuguese also require `espeak-ng` to be installed separately and available on `PATH`. On macOS use `brew install espeak-ng`; on Debian or Ubuntu use `sudo apt install espeak-ng`. On Windows, install an eSpeak NG build and add its executable directory to `PATH`.

```bash
ruby bin/slovoklad-tts install kokoro
```

Choose a language code from the list shown during installation, then choose one of its voices. For a non-interactive installation, specify both:

```bash
ruby bin/slovoklad-tts install kokoro --language a --voice af_heart
```

Inspect or change the language and voice:

```bash
ruby bin/slovoklad-tts languages kokoro
ruby bin/slovoklad-tts language kokoro
ruby bin/slovoklad-tts language kokoro b
ruby bin/slovoklad-tts voices kokoro
ruby bin/slovoklad-tts voice kokoro bf_emma
```

Generate the persistent command and start SlovoKlad:

```bash
TTS_COMMAND="$(ruby bin/slovoklad-tts command kokoro)"
bundle exec ruby app.rb --speech-command "$TTS_COMMAND" --speech-voice af_heart --speech-lang a languages.json
```

To remove the managed Kokoro environment and downloaded model/voice cache:

```bash
ruby bin/slovoklad-tts uninstall kokoro
```

The official Kokoro-82M model does not include Russian. A separate community Russian port exists with its own G2P pipeline, voices, and OpenRAIL model license; it is not included in this managed installer. The current Silero integration is the managed Russian option.

### Other engines

The three catalogue entries are supported integration targets, not an exclusive list. You can use any compatible engine or your own persistent worker, even if it is not listed. TTS runtimes and model files are stored outside the SlovoKlad Git repository.

## Build a standalone application

SlovoKlad can be packaged with [Tebako](https://github.com/tamatebako/tebako). Install Ruby, Mise, Tebako, the application dependencies, and ImageMagick, then run:

```bash
ruby build.rb
```

The build script detects the host operating system and creates the corresponding files under `dist/`. Cross-platform builds must be run on the respective target operating system.

- **macOS:** the build uses `iconutil`. The `.app` bundle tries iTerm2 first and Ghostty as a fallback; one of them must be installed to launch the bundle.
- **Linux:** ImageMagick generates the PNG icon. Run `./dist/linux/install.sh` to install the application in your user menu, or launch `./dist/linux/Slovoklad` directly.
- **Windows:** ImageMagick generates the ICO icon, and [rcedit](https://github.com/electron/rcedit) must be installed and available on `PATH`.

## Input-field keyboard shortcuts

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

## Fonts and writing styles

For Hebrew and Cyrillic, handwritten letters can look different from their printed forms. SlovoKlad can switch between writing styles with **F3** (toggle handwritten lettering), provided the selected font supports the relevant characters.

For iTerm2, the previous recommended setup uses:

1. **JetBrains Mono Regular** as the regular font.
2. **Victor Mono Regular** as the Non-ASCII Font.
3. In **Manage Special Exceptions for this Font**, add the range `U+2500`–`U+259F` and assign it to JetBrains Mono (or the font used for the box-drawing characters).

Restart iTerm2 after changing the font configuration.

On macOS, install the fonts with Homebrew:

```bash
brew install --cask font-victor-mono
brew install --cask font-jetbrains-mono
```

For Ghostty, the repository's [configuration example](ghostty-config.txt) includes the font setup:

```ini
font-family = "JetBrains Mono", "Victor Mono"
font-style = "Regular"
font-style-italic = "Italic"
```

Font rendering can vary by terminal, operating system, and installed font version.

## Additional terminal configuration

For iTerm2, turn off **Settings → Profiles → Terminal → Save lines to scrollback in alternate screen mode** if you encounter scrollback problems while using SlovoKlad.

The repository's [Ghostty configuration example](ghostty-config.txt) contains additional SlovoKlad-related settings and key bindings. Review it before copying it into `~/.config/ghostty/config`, because it also contains personal appearance settings such as theme, background, and font size.

## Right-to-left text

SlovoKlad manages the terminal's bidirectional-text mode itself; the RTL setting in iTerm2 does not need to be enabled for the application's own handling. Arabic rendering has been reported to work in the tested iTerm2 and Ghostty setups without an additional manual Arabic-shaping step. Rendering and editing behavior can still vary, especially in mixed-direction text; see [Known limitations](#known-limitations).

## Updating development tools and dependencies

For a development checkout using Homebrew and Mise, the following commands update the local toolchain and Ruby dependencies:

```bash
brew update
brew upgrade mise fribidi
mise upgrade ruby
bundle update --bundler
bundle update
bundle install
```

Be aware that `bundle update` may update dependency versions within the constraints in the Gemfile and change the lockfile. Review the resulting changes before committing them.

### Running the automated tests

The test suite uses Ruby's Minitest library and can be run without installing the application's runtime gems:

```bash
ruby test/run.rb
```

GitHub Actions runs this suite on Windows, macOS, and Linux for changes to the project.

## Keyboard shortcuts and configuration

SlovoKlad includes extensive shortcuts for navigation, editing, selection, and study sessions. Use the built-in help (**?**) for the current context.

For additional terminal setup, see:

- [iTerm2 key bindings](SlovoKlad.itermkeymap)
- [Ghostty configuration](ghostty-config.txt)

To inspect all command-line options:

```bash
ruby app.rb --help
```

## Known limitations

- Hebrew niqqud are not currently rendered reliably because of a limitation in Ratatui's handling of combining marks ([Ratatui issue #2855](https://github.com/ratatui/ratatui/issues/2855)).
- In mixed bidirectional (Bidi) text, navigation, selection, and editing may not yet work reliably in all cases.

## License

See [LICENSE](LICENSE).
