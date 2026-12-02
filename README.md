# 1. ABOUT SLOVOKLAD

<p align="center">
  <img src="assets/logo.webp" alt="SlovoKlad logo" width="300">
</p>

**SlovoKlad** (RU: “word treasure”) is a TUI dashboard and study aid. You decide what to learn and when to learn it. Flashcards are only marked as **learned** when you say they are. With several study methods to choose from, you can pick the one that works best for you.

The manuals are in the `docs` folder. **SlovoKlad** also has a built-in help system; press **?** in the application to open it. During an active study session, pressing **?** opens the dedicated study session help screen, without interrupting the session.

1.1. Known limitations

- Hebrew niqqud are not currently rendered reliably. This is due to a limitation in Ratatui's handling of combining marks [Ratatui issue #2855](https://github.com/ratatui/ratatui/issues/2855).
- In mixed bidirectional (Bidi) text, navigation, selection, and editing may not yet work reliably in all cases.

# 2. QUICK START

## 2.1 Prerequisites

Install GNU FriBidi for your platform:

* macOS: `brew install fribidi`
* Debian/Ubuntu: `sudo apt install libfribidi0`
* Fedora: `sudo dnf install fribidi`
* Arch Linux: `sudo pacman -S fribidi`
* Windows (MSYS2 MinGW 64-bit): `pacman -S mingw-w64-x86_64-fribidi`; ensure `C:\\msys64\\mingw64\\bin` is on PATH so Ruby can find the DLL.

## 2.2 Install Mise

Download and install [Mise](https://mise.jdx.dev). This automatically loads the correct Ruby version for the app when you enter the project folder.

## 2.3 Clone the Application

Open your terminal and download this repository to your machine:

```bash
git clone https://github.com/Ikuyu/slovoklad.git
cd slovoklad
```

Replace the repository URL with the actual URL if it differs.

## 2.4 Install Dependencies

Install the application's Ruby dependencies using Bundler:

```bash
bundle install
```

## 2.5 Launch the Application

You are now ready to launch the dashboard. Provide the included `example.json` file to instantly seed your interface with the multi-language test environment:

```bash
bundle exec ruby app.rb example
# No need to add .json
```

## 2.6 Build a Standalone Executable

**SlovoKlad** can be packaged as a standalone executable using [Tebako](https://github.com/tamatebako/tebako).

Make sure Ruby, Mise, Tebako and the application dependencies are installed. ImageMagick is also required to generate the application icons.

Run the build script from the project root:

```bash
ruby build.rb
```

The build script automatically detects the current operating system and creates the executable and corresponding application icon for that platform.

The resulting directory structure is:

```text
dist/
├── macos/
│   ├── Slovoklad
│   ├── Slovoklad.app/
│   └── Slovoklad.icns
├── windows/
│   ├── Slovoklad.exe
│   └── Slovoklad.ico
└── linux/
    ├── Slovoklad
    ├── Slovoklad.png
    ├── Slovoklad.desktop
    └── install.sh
```

Only the executable and application files for the current build platform are created or updated. Existing builds for other platforms are preserved.

### Platform-specific requirements and instructions

**macOS**

The build uses the standard macOS `iconutil` utility to generate the ICNS icon.

Two ways to run SlovoKlad are available:

- Run the standalone executable from a terminal.
- Double-click `Slovoklad.app` in Finder.

The application bundle automatically tries to launch iTerm2 first and Ghostty as a fallback. One of these terminal emulators must be installed to use the application bundle.

**Linux**

ImageMagick is used to generate the PNG application icon.

To add SlovoKlad to the desktop application menu, run the installer:

```bash
./dist/linux/install.sh
```

The installer copies the executable and icon to the user's local application directory and creates a desktop entry.

Alternatively, run the standalone executable directly:

```bash
./dist/linux/Slovoklad
```

**Windows**

ImageMagick is used to generate the ICO application icon. The build script also requires [rcedit](https://github.com/electron/rcedit) to embed the icon into the Windows executable.

Make sure `rcedit` is installed and available in `PATH` before running the build.

Run the executable from PowerShell:

```powershell
.\\dist\\windows\\Slovoklad.exe
```

### Cross-platform builds

Tebako builds for the current host operating system. To produce executables for other operating systems, run the build script on the respective platform.

The build script checks for the required tools and reports missing dependencies before starting the build.

## 2.7 Available Command Line Options

You can inspect all available commands, input operations, and export configurations by using the standard help flags:

```bash
ruby app.rb -h
# or alternatively
ruby app.rb --help
```

# 3. IMPORTANT

**SlovoKlad** cannot run in the default **macOS Terminal** app because it requires a modern terminal emulator. Its user interface is built with Ratatui Ruby, which provides Ruby bindings for Ratatui, a Rust-based TUI library.

### Supported terminal emulators

The application has been tested in the following terminal emulators:

- iTerm2
- Ghostty

### Right-to-left text support

In **iTerm2**, support for bidirectional (RTL) characters can be enabled or disabled. **SlovoKlad** manages RTL support itself, regardless of whether this feature is enabled in iTerm2.

Arabic contextual shaping with FriBidi's `fribidi_shape_arabic` seems not needed for the tested iTerm2 and Ghostty setups; both render the Arabic sample correctly.

### Keyboard shortcuts

To use **Alt** shortcuts on macOS, configure the Option key as a Meta key in your preferred terminal emulator:

- **Ghostty:** Add the following line to `~/.config/ghostty/config`:
  `macos-option-as-alt = left`
- **iTerm2:** Go to **Settings > Profiles > Keys** and set `Left Option Key` to `Esc+`.

#### iTerm2 keyboard configuration

The usual macOS keyboard shortcuts also work in **iTerm2** when `SlovoKlad.itermkeymap` is imported via **Settings > Profiles > Keys > Key Bindings > Presets…**.

If you want to use Command+1 through Command+5 (study sessions) in addition to Alt+1 through Alt+5, go to **Settings > Keys > Navigation Shortcuts > Shortcut to activate a tab** and change the modifier from Command to a different key combination.

#### Ghostty keyboard configuration

The corresponding Ghostty keyboard configuration is provided in `ghostty-config.txt`.

### Mouse context menus and modifier-click selection

To use SlovoKlad's mouse context menus and multi-selection in **iTerm2**, enable the following settings:

1. Open **Settings > Pointer > General**.
2. Enable **Right click reported to apps, does not open menu**.
3. Enable **^-click reported to apps, does not open menu**.

These settings allow iTerm2 to forward right-click and Control-click events to SlovoKlad, rather than handling them with iTerm2's own context menu.

- **Right-click** opens the SlovoKlad tree context menu.
- **Ctrl+left-click** adds or removes individual items from the tree selection.
- **Shift+left-click** selects a contiguous range of tree items. iTerm2 must forward the Shift-click event to the application for this to work.

In **Drill**, **Quiz**, **Multiple Choice**, and **Two of a Kind**, you can use the **middle mouse button (middle-click)** to exclude the current card, just like pressing **Tab**. On macOS, if your mouse or trackpad does not provide a middle-click action, you can use the [MiddleClick](https://github.com/artginzburg/MiddleClick) utility to map a gesture to a middle-click.

### Fonts and writing styles

In scripts such as Hebrew and Cyrillic, handwritten (cursive) letters have different forms from printed letters. To display both correctly in **iTerm2**:

1. Go to **Settings > Profiles > Text**.
2. Set the regular font to `JetBrains Mono Regular` and the Non-ASCII Font to `Victor Mono Regular`. Then click `Manage Special Exceptions for this Font`, click `+`, and add the range `U+2500`–`U+259F`, assigning it to **JetBrains Mono** or whichever font you’re currently using.
3. Restart **iTerm2**.

In **SlovoKlad**, press `F3` to switch between the writing styles, if your font supports it.

On macOS, you can easily install both fonts with [Homebrew](https://brew.sh):

```bash
brew install --cask font-victor-mono
brew install --cask font-jetbrains-mono
```

#### Ghostty font configuration

In **Ghostty**, add the following lines to `~/.config/ghostty/config`:

```ini
font-family = "JetBrains Mono", "Victor Mono"
font-style = "Regular"
font-style-italic = "Italic"
```

### Terminal configuration

If you’re using macOS, copy the contents of `ghostty-config.txt` into `~/.config/ghostty/config`.

For **iTerm2** only: turn off **Settings > Profiles > Terminal > Save lines to scrollback in alternate screen mode** to prevent scrollback issues.

# 4. UPDATE THE DEVELOPMENT TOOLS AND APPLICATION DEPENDENCIES

Run the following commands to update Ruby, Mise, FriBidi, Bundler, and the application's Ruby dependencies to their latest available versions.

```bash
# Update Homebrew and upgrade Mise and FriBidi
brew update
brew upgrade mise fribidi

# Upgrade Ruby managed by Mise
mise upgrade ruby

# Update Bundler and the application's dependencies
bundle update --bundler
bundle update
bundle install
```

# 5. SPEECH CONFIGURATION (Text-to-Speech)

SlovoKlad can pronounce terms using text-to-speech (TTS). You can configure the speech command and voice using command-line flags.

The application uses a flexible validation strategy for the --speech-command parameter:

- For traditional commands like macOS say or Linux espeak, both {text} and {voice} placeholders are required.
- For custom local engines (such as Piper), only {text} is required.

## 5.1 Using Default System Speech Engines

- macOS (say):
```bash
bundle exec ruby app.rb --speech-command 'say -v {voice} {text}' --speech-voice 'Milena' languages.json
```
- Linux (espeak):
```bash
bundle exec ruby app.rb --speech-command 'espeak -v {voice} "{text}"' --speech-voice 'ru' languages.json
```

## 5.2 Using Local Offline Engines (e.g. Piper)

If you want to use a fast, local neural TTS engine like Piper without relying on system-wide voice flags, you can pipe the output directly into an audio player (like afplay on macOS):

```bash
# Example wrapper or launch command using a local Piper ONNX model
bundle exec ruby app.rb \\
  --skip-startup \\
  --speech-command 'echo "{text}" | piper --model "./models/ru_RU-irina-medium.onnx" --output_file /tmp/piper_speech.wav && afplay /tmp/piper_speech.wav' \\
  --speech-voice 'irina' \\
  --speech-lang 'ru' \\
  languages.json
  ```

# 6. KEYBOARD SHORTCUTS FOR INPUT FIELDS

## 6.1 Editing

| Shortcut | Action |
|---|---|
| `Control+X` | Cut the selected text and copy it to the system clipboard. |
| `Control+Y`, `Control+Shift+Z` | Redo (`Control+Shift+Z` doesn't work in all terminals). `Control+Shift+Z` works by default in **Ghostty**. To enable it in **iTerm2**, import `SlovoKlad.itermkeymap` via **Settings > Profiles > Keys > Key Bindings > Presets…**. |
| `Control+Z` | Undo. |
| `Control+T` | Swap the character behind the insertion point with the character in front of it. |

## 6.2 Navigation

| Shortcut | Action |
|---|---|
| `Control+F`, `→` | Move one character forwards. |
| `Control+B`, `←` | Move one character backwards. |
| `Fn↑`, `Fn←`, `Alt+↑`, `Control+A` | Move the insertion point to the beginning of the line. |
| `Fn↓`, `Fn→`, `Alt+↓`, `Control+E` | Move the insertion point to the end of the line. |
| `Alt+F`, `Alt+→` | Move the insertion point to the end of the next word. |
| `Alt+B`, `Alt+←` | Move the insertion point to the beginning of the previous word. |
| `Control+L` | Centre the insertion point in the text. |
| `Tab`, `Control+P` | Move to the next input field. |
| `Backtab`, `Control+N` | Move to the previous input field. |

## 6.3 Removing Text

| Shortcut | Action |
|---|---|
| `Control+W`, `Alt+Backspace` | Delete the word to the left of the insertion point. |
| `Alt+D`, `Fn+Alt+Backspace` | Delete the word to the right of the insertion point. |
| `Control+H`, `Backspace` | Delete the character to the left of the insertion point. |
| `Control+D`, `Fn+Backspace` | Delete the character to the right of the insertion point. |
| `Control+K` | Delete the text from the insertion point to the end of the line. |
| `Control+U` | Delete the text from the insertion point to the beginning of the line. |

## 6.4 Selecting Text

| Shortcut | Action |
|---|---|
| `Control+Shift+A` | Select all text. |
| `Shift+↑`, `Fn+Shift+↑`, `Fn+Shift+←`, `Alt+Shift+↑` | Extend the selection to the beginning of the line. |
| `Shift+↓`, `Fn+Shift+↓`, `Fn+Shift+→`, `Alt+Shift+↓` | Extend the selection to the end of the line. |
| `Control+Shift+F`, `Shift+→` | Extend the selection one character to the right. |
| `Control+Shift+B`, `Shift+←` | Extend the selection one character to the left. |
| `Alt+Shift+F`, `Alt+Shift+→` | Extend the selection to the end of the current word. Press again to extend it to the end of the next word. |
| `Alt+Shift+B`, `Alt+Shift+←` | Extend the selection to the beginning of the current word. Press again to extend it to the beginning of the previous word. |
| `Control+Shift+L` | Extend the selection to the centre of the text. |
