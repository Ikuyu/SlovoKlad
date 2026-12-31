# SlovoKlad installation

The supported installer entry points are:

- macOS / Linux: `install.sh`
- Windows PowerShell: `install.ps1`

The guided installer supports two modes:

- **Ruby + Git (source):** installs the application from the repository and prepares its Ruby environment.
- **Standalone executable:** downloads the platform-specific Tebako v2 release asset. It does not install Ruby, Mise, Git, or native build tools.

The standalone option requires the matching release asset to have been published. The installer does not build an executable locally.

## Prerequisites

Common requirements: `curl` and `unzip` on macOS/Linux, or `curl.exe` on Windows.

For **Ruby + Git (source)** mode, Git is also required. If Mise must be bootstrapped on macOS/Linux, `tar` and `shasum` or `sha256sum` are also required. The installer installs Mise when it is not already available, then uses the Ruby version declared in the repository's `mise.toml` (currently `latest`). It installs Bundler into that Mise-managed Ruby and installs SlovoKlad's gems into the application's private `vendor/bundle` directory. Native build tools and GNU FriBidi development files are detected and the installer offers to install missing dependencies for supported platforms. A system-wide Ruby or Bundler installation is not required.

For **Standalone executable** mode, only the matching published release asset and the shared launcher assets are downloaded. Ruby, Mise, Git, `tar`, and native build tools are not needed; `unzip` is still used to install the recommended user fonts.

Mise and Ruby are installed for the current user in source mode. Interactive installer choices (such as installation mode, yes/no, and terminal selection) are accepted with a single keypress; pressing Enter selects the displayed default. The data-folder prompt remains a normal text-entry prompt. Native dependencies are installed through the platform's conventional package manager, only after confirmation and only in source mode:
- **macOS:** Xcode Command Line Tools and Homebrew; if Homebrew is missing, the installer offers to install it using the official Homebrew installer. FriBidi is installed with `brew install fribidi`.
- **Fedora:** `dnf` installs GCC, make, pkg-config, and `fribidi-devel`.
- **Debian / Ubuntu / Linux Mint:** `apt` installs build-essential, pkg-config, and `libfribidi-dev`.
- **openSUSE Leap / Tumbleweed:** `zypper` installs GCC, make, pkg-config, and `fribidi-devel`.
- **Arch Linux / Manjaro:** `pacman` installs base-devel, pkgconf, and `fribidi`.
- **Windows:** MSYS2 MinGW 64-bit installs the compiler toolchain and FriBidi. When winget is available and MSYS2 is missing, the installer offers to install MSYS2 first.

System package installation may request administrator credentials. Declining it stops the installer before Bundler tries to compile native dependencies. Existing package-manager installations are left to their package manager for future updates; the SlovoKlad uninstaller never removes system dependencies. See the README for manual installation commands and Windows MSYS2 details.

## Installation locations

- macOS / Linux: `~/.local/share/slovoklad`
- Windows: `%LOCALAPPDATA%\SlovoKlad`

The installer asks where SlovoKlad should keep personal data. The default is the user's **Documents/SlovoKlad** folder; enter another path at the prompt to choose a different location. On Linux, the installer uses the Documents path reported by `xdg-user-dir` when available. The selected folder is created if needed, converted to an absolute path, and recorded with the installation so the launcher and uninstaller refer to the same location. It becomes the working directory for the launcher, so the default library file (`slovoklad.json`) is stored there. The application still stores its preferences separately in the operating system's standard per-user configuration directory.

- macOS / Linux program: `~/.local/share/slovoklad`
- Windows program: `%LOCALAPPDATA%\SlovoKlad`
- macOS / Linux data: `~/Documents/SlovoKlad` by default
- Windows data: the Windows Documents known folder, then `SlovoKlad`

The command-line launcher is `~/.local/bin/slovoklad` on macOS/Linux or `%LOCALAPPDATA%\SlovoKlad\bin\slovoklad.cmd` on Windows. The installer adds its launcher directory to the user's PATH; open a new terminal session before using `slovoklad` from any working directory.

The installer also creates a graphical launcher that opens the TUI in a terminal:
- macOS: `~/Applications/SlovoKlad.app`; when both Ghostty and iTerm2 are installed, the installer asks which one to use. It validates iTerm2 3.7.3 or newer if iTerm2 is selected. At least one of Ghostty or iTerm2 must be installed; Apple Terminal is not supported.
- Linux: a `.desktop` entry in the user's applications directory. **Ghostty is required**; other terminal emulators have not been tested and may not work with SlovoKlad.
- Windows: Start Menu and Desktop shortcuts. **Ghostty is required**; Windows Terminal, Command Prompt, and other terminal emulators have not been tested and may not work with SlovoKlad.

The installer refuses to overwrite an arbitrary existing program target directory. The macOS/Linux shell installer can reuse a recognized standalone installation when updating its package; source checkouts are only resumed when their installer marker and repository state are recognized. It does not run `git pull` or replace local source changes.

## Fonts

The installer downloads and installs the Regular TTF faces of JetBrains Mono, Victor Mono, Bloxwap Mono Hebrew, and Bloxwap Mono Arabic for the current user. JetBrains Mono is obtained from its official latest GitHub release; Victor Mono is pinned to a specific upstream commit for repeatable downloads. The Bloxwap archives are downloaded from the official font project's release.

The installer never installs fonts system-wide or requires administrator privileges. On Windows, it also leaves an existing Windows font registration with the same display name untouched; it records the exact font registration name and file path for safe removal.

Official font sources:
- [Bloxwap Font installation and downloads](https://bloxwap.github.io/font/docs/installation/)
- [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono)
- [Victor Mono](https://github.com/rubjo/victor-mono)

## Ghostty

The installer backs up the existing config and appends a marked SlovoKlad settings block if one is not already present. It does not replace personal appearance settings such as theme, background, or font size.

The installer adds the SlovoKlad keybindings, font fallback, and mouse-shift capture in a clearly marked block. It also adds `macos-option-as-alt = left` on macOS. It preserves personal appearance settings (theme, background, font size) and creates a timestamped backup before editing. The full reference configuration remains in [ghostty-config.txt](ghostty-config.txt).

Restart Ghostty after changing its config or installing fonts.

## iTerm2 (macOS)

SlovoKlad requires **iTerm2 3.7.3 or newer**. The macOS installer checks the installed version when iTerm2 is selected as the launch terminal and stops with an update message if the version is too old or cannot be determined. SlovoKlad also checks the version at runtime when launched inside iTerm2.

The macOS installer always adds a dedicated **SlovoKlad** profile through iTerm2 Dynamic Profiles, whether or not iTerm2 is currently installed and regardless of which launch terminal you select. If you install iTerm2 later, the profile is ready to use. It includes the key mappings, Option-key behavior, regular and Non-ASCII fonts, and Unicode font exceptions. When iTerm2 is selected as the launch terminal, the SlovoKlad macOS app launcher opens a window using this profile. Your existing profiles and default profile are left unchanged. The profile file is [`SlovoKlad.itermprofile.json`](SlovoKlad.itermprofile.json); for a manual installation, copy it to `~/Library/Application Support/iTerm2/DynamicProfiles/`.

The profile maps Command+1 through Command+5 to SlovoKlad shortcuts, so those combinations do not switch tabs while using the SlovoKlad profile. It also disables **Save lines to scrollback in alternate screen mode** for SlovoKlad.

For iTerm2, the installer also installs an AutoLaunch helper that changes only the ASCII **Normal Font** when F3 is enabled. It reads the current font size from the active session, preserves that size, and restores the original font when F3 is disabled. The Non-ASCII font and Hebrew/Arabic special-font ranges are not changed. To activate the helper, install iTerm2's Python runtime once via **Scripts → Manage → Install Python Runtime**, then restart iTerm2. The helper is optional; without the Python runtime, SlovoKlad continues to work and iTerm2 retains its normal italic behavior.

One setting still requires manual attention:

- Under **Settings → Pointer**, enable **Right click reported to apps, does not open menu** and **^-click reported to apps, does not open menu**.

iTerm2 documents the alternate-screen scrollback preference at https://iterm2.com/documentation-preferences-profiles-terminal.html.

## What the installer does not promise

- It does not install iTerm2 itself.
- It does not overwrite existing terminal profiles or user key mappings.
- It cannot guarantee that a terminal/font combination renders every mixed-direction string identically; verify Hebrew niqqud and Arabic shaping in your own terminal.
- It does not build standalone packages locally. Standalone mode downloads a published release asset; it is unavailable until the matching Tebako v2 asset exists in GitHub Releases.

## Uninstall

Use the matching uninstaller from the repository:

- macOS / Linux: download `uninstall.sh` and run it with `bash uninstall.sh`.
- Windows: download `uninstall.ps1` and run it from PowerShell.

The uninstaller asks for confirmation before removing anything. It removes the SlovoKlad program directory, its command-line and graphical launchers, and only font files recorded in the installer's manifest. The installer leaves pre-existing font files untouched, so the uninstaller does too.

It also removes only the marked SlovoKlad block from the Ghostty config, making a timestamped backup first. On macOS/Linux it removes the exact SlovoKlad PATH entries from the common shell profiles and backs up any profile it changes. On Windows it removes the installer's PATH entry and only the font registry values that still point to the corresponding installer-created font files.

**Personal vocabulary and other user data are never deleted.** The selected data folder (by default `Documents/SlovoKlad`) remains in place. If you want to remove it, do so separately after making your own backup.

The uninstallers do not remove Mise or the Ruby version it installed. Mise may be shared by other projects, so these user-level tools are deliberately retained. The SlovoKlad-specific gems in `vendor/bundle` are inside the program directory and are removed with it.

On macOS, the uninstaller removes the installer-managed SlovoKlad Dynamic Profile and keeps a timestamped backup in iTerm2's `SlovoKladProfileBackups` folder. It does not alter your other iTerm2 profiles or the default profile. Ghostty config backups and uninstall-time backups are retained.
