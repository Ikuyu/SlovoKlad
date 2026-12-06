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

### The workspace

<p align="center">
  <img src="screenshots/startup_screen.gif" alt="SlovoKlad startup screen" width="720">
</p>

<p align="center">
  <img src="screenshots/tree.png" alt="Vocabulary tree" width="49%">
  <img src="screenshots/table.png" alt="Vocabulary table" width="49%">
</p>

### Study modes

<p align="center">
  <img src="screenshots/drill.png" alt="Drill study mode" width="49%">
  <img src="screenshots/quiz.png" alt="Quiz study mode" width="49%">
</p>
<p align="center">
  <img src="screenshots/multiple_choice.png" alt="Multiple Choice study mode" width="49%">
  <img src="screenshots/play_memory.png" alt="Play Memory study mode" width="49%">
</p>
<p align="center">
  <img src="screenshots/two_of_a_kind.png" alt="Two of a Kind study mode" width="49%">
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

### Optional TTS engine manager

The `slovoklad-tts` utility is entirely optional. It is a convenience tool for users who want to inspect SlovoKlad's catalogue of four supported local-engine integrations: Piper, Silero, Kokoro, and Qwen3-TTS. You do not need to install or use this utility to use text-to-speech in SlovoKlad.

You are **not limited to these four engines**. You can install, manage, and configure another speech engine yourself, then connect it to SlovoKlad with `--speech-command`. You can also provide your own persistent worker, as long as it follows the JSON-lines request and WAV-response protocol described above. SlovoKlad does not require the engine to appear in the `slovoklad-tts` catalogue.

For users who choose to use the optional utility, the current commands are:

```bash
ruby bin/slovoklad-tts list
ruby bin/slovoklad-tts installed
ruby bin/slovoklad-tts where
```

At present, the utility provides the engine catalogue and platform-specific storage location only. Automated installation and removal are not enabled yet. Model files and language runtimes are kept outside the SlovoKlad repository, whether you manage them yourself or use a future managed installer.

## Build a standalone application

SlovoKlad can be packaged with [Tebako](https://github.com/tamatebako/tebako). Install Ruby, Mise, Tebako, the application dependencies, and ImageMagick, then run:

```bash
ruby build.rb
```

The build script detects the host operating system and creates the corresponding files under `dist/`. Cross-platform builds must be run on the respective target operating system.

- **macOS:** the build uses `iconutil`. The `.app` bundle tries iTerm2 first and Ghostty as a fallback; one of them must be installed to launch the bundle.
- **Linux:** ImageMagick generates the PNG icon. Run `./dist/linux/install.sh` to install the application in your user menu, or launch `./dist/linux/Slovoklad` directly.
- **Windows:** ImageMagick generates the ICO icon, and [rcedit](https://github.com/electron/rcedit) must be installed and available on `PATH`.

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
