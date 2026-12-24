#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/Ikuyu/SlovoKlad.git"
REPO_BRANCH="${SLOVOKLAD_BRANCH:-feature/cross-platform-installer}"
INSTALL_DIR="${SLOVOKLAD_INSTALL_DIR:-$HOME/.local/share/slovoklad}"
BIN_DIR="${SLOVOKLAD_BIN_DIR:-$HOME/.local/bin}"
FONT_TMP="$(mktemp -d)"
BACKUP_SUFFIX="$(date +%Y%m%d-%H%M%S)"
trap 'rm -rf "$FONT_TMP"' EXIT

info() { printf '\n%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

run_with_spinner() {
  local message="$1" log_file spinner_pid command_pid status
  shift
  log_file="$(mktemp)"
  if [[ -t 2 && "${TERM:-}" != dumb ]]; then
    (
      local frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
      local index=0
      while :; do
        printf '\r\033[36m%s\033[39m %s' "${frames[index % ${#frames[@]}]}" "$message" >&2
        index=$((index + 1))
        sleep 0.1
      done
    ) &
    spinner_pid=$!
    "$@" >"$log_file" 2>&1 &
    command_pid=$!
    if wait "$command_pid"; then status=0; else status=$?; fi
    kill "$spinner_pid" 2>/dev/null || true
    wait "$spinner_pid" 2>/dev/null || true
    printf '\r\033[2K' >&2
  else
    if "$@" >"$log_file" 2>&1; then status=0; else status=$?; fi
  fi
  if (( status != 0 )); then
    cat "$log_file" >&2
    rm -f "$log_file"
    return "$status"
  fi
  rm -f "$log_file"
}


case "$(uname -s)" in
  Darwin) OS=macos; FONT_DIR="$HOME/Library/Fonts" ;;
  Linux) OS=linux; FONT_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/fonts" ;;
  *) fail "Use install.ps1 on Windows." ;;
esac

read_key_choice() {
  local prompt="$1" choices="$2" default="$3" answer allowed
  if [[ -t 0 ]]; then
    while true; do
      printf '%s %s ' "$prompt" "$choices" >&2
      answer=''
      IFS= read -r -n 1 answer || true
      printf '\n' >&2
      answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
      [[ -z "$answer" ]] && answer="$default"
      allowed="${choices//[^[:alpha:]]/}"
      allowed="$(printf '%s' "$allowed" | tr '[:upper:]' '[:lower:]')"
      if [[ "$allowed" == *"$answer"* ]]; then printf '%s' "$answer"; return 0; fi
      printf 'Please press one of the displayed keys.\n' >&2
    done
  else
    IFS= read -r answer || true
    answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
    [[ -z "$answer" ]] && answer="$default"
    printf '%s' "$answer"
  fi
}
ask_to_install() {
  local prompt="$1" answer
  [[ -t 0 ]] || fail "$prompt Run the installer interactively to approve dependency installation."
  answer="$(read_key_choice "$prompt" '[y/N]' 'n')"
  [[ "$answer" == y ]] || fail "Dependency installation was declined."
}
run_as_root() {
  if [[ "$EUID" -eq 0 ]]; then "$@"
  elif command -v sudo >/dev/null 2>&1; then sudo "$@"
  else fail "Administrator privileges are required to install system dependencies (sudo not found)."; fi
}
ensure_native_dependencies() {
  if [[ "$OS" == macos ]]; then
    if ! xcode-select -p >/dev/null 2>&1; then
      ask_to_install "Xcode Command Line Tools are required. Start their installation now?"
      xcode-select --install || true
      fail "Finish installing Xcode Command Line Tools, then run the SlovoKlad installer again."
    fi
    if ! command -v brew >/dev/null 2>&1; then
      if [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"
      elif [[ -x /usr/local/bin/brew ]]; then eval "$(/usr/local/bin/brew shellenv)"
      fi
    fi
    if ! command -v brew >/dev/null 2>&1; then
      ask_to_install "Homebrew is not installed. Install Homebrew now? Its official installer may request your macOS password."
      NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
      if [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"
      elif [[ -x /usr/local/bin/brew ]]; then eval "$(/usr/local/bin/brew shellenv)"
      fi
    fi
    command -v brew >/dev/null 2>&1 || fail "Homebrew installation did not complete."
    if ! { command -v pkg-config >/dev/null 2>&1 && pkg-config --exists fribidi; } &&
       ! brew list --versions fribidi >/dev/null 2>&1; then
      ask_to_install "GNU FriBidi is not available. Install it through Homebrew now?"
      brew install fribidi
    fi
    return
  fi
  local os_id os_like manager
  local -a packages
  os_id="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID:-}")"
  os_like="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID_LIKE:-}")"
  case " $os_id $os_like " in
    *" fedora "*|*" rhel "*|*" centos "*) manager=dnf; packages=(gcc make pkgconf-pkg-config fribidi-devel) ;;
    *" opensuse "*|*" opensuse-"*|*" suse "*) manager=zypper; packages=(gcc make pkg-config fribidi-devel) ;;
    *" debian "*|*" ubuntu "*|*" linuxmint "*) manager=apt-get; packages=(build-essential pkg-config libfribidi-dev) ;;
    *" arch "*|*" manjaro "*) manager=pacman; packages=(base-devel pkgconf fribidi) ;;
    *) fail "Unsupported Linux distribution ($os_id). Install a C compiler, make, pkg-config, and the GNU FriBidi development package, then rerun the installer." ;;
  esac
  local need_install=0
  command -v cc >/dev/null 2>&1 || need_install=1
  command -v make >/dev/null 2>&1 || need_install=1
  if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --exists fribidi; then need_install=1; fi
  if [[ "$need_install" -eq 1 ]]; then
    ask_to_install "Native build tools and GNU FriBidi development files are missing. Install them using $manager?"
    case "$manager" in
      apt-get) run_as_root apt-get update; run_as_root apt-get install -y "${packages[@]}" ;;
      dnf) run_as_root dnf install -y "${packages[@]}" ;;
      zypper) run_as_root zypper --non-interactive install "${packages[@]}" ;;
      pacman) run_as_root pacman -S --needed --noconfirm "${packages[@]}" ;;
    esac
  fi
  command -v cc >/dev/null 2>&1 || fail "A C compiler is still unavailable after dependency installation."
  command -v make >/dev/null 2>&1 || fail "make is still unavailable after dependency installation."
  pkg-config --exists fribidi || fail "GNU FriBidi development files are still unavailable after dependency installation."
}
ensure_native_dependencies

DOCUMENTS_DIR="$HOME/Documents"
[[ -d "$DOCUMENTS_DIR" ]] && DOCUMENTS_DIR="$(cd "$DOCUMENTS_DIR" && pwd -P)"
DEFAULT_DATA_DIR="$DOCUMENTS_DIR/SlovoKlad"
if [[ "$OS" == linux ]] && command -v xdg-user-dir >/dev/null; then
  DOCUMENTS_DIR="$(xdg-user-dir DOCUMENTS 2>/dev/null || true)"
  [[ -n "$DOCUMENTS_DIR" ]] && DEFAULT_DATA_DIR="$DOCUMENTS_DIR/SlovoKlad"
fi
if [[ -t 0 ]]; then
  printf 'SlovoKlad data folder [%s]: ' "$DEFAULT_DATA_DIR"
  IFS= read -r DATA_DIR_INPUT || true
else
  DATA_DIR_INPUT=""
fi
DATA_DIR="${DATA_DIR_INPUT:-$DEFAULT_DATA_DIR}"
case "$DATA_DIR" in
  "~") DATA_DIR="$HOME" ;;
  "~/"*) DATA_DIR="$HOME/${DATA_DIR#~/}" ;;
esac

for cmd in git curl unzip; do
  command -v "$cmd" >/dev/null || fail "$cmd is required; install it and retry."
done

TERMINAL_CHOICE=terminal
if [[ "$OS" == macos ]]; then
  DEFAULT_TERMINAL_CHOICE=i
  EXISTING_LAUNCHER="$HOME/Applications/SlovoKlad.app/Contents/MacOS/SlovoKlad"
  if [[ -f "$EXISTING_LAUNCHER" ]]; then
    if grep -Fq 'case "ghostty" in' "$EXISTING_LAUNCHER"; then DEFAULT_TERMINAL_CHOICE=g
    elif grep -Fq 'case "iterm" in' "$EXISTING_LAUNCHER"; then DEFAULT_TERMINAL_CHOICE=i
    fi
  fi
  TERMINAL_ANSWER="$(read_key_choice "Choose the terminal for the SlovoKlad launcher: Ghostty [g] / iTerm2 [i]" '[g/i]' "$DEFAULT_TERMINAL_CHOICE")"
  case "$TERMINAL_ANSWER" in
    g) TERMINAL_CHOICE=ghostty ;;
    i) TERMINAL_CHOICE=iterm ;;
  esac
fi

if [[ "$OS" == macos && -e "$HOME/Applications/SlovoKlad.app" ]]; then
  EXISTING_APP="$HOME/Applications/SlovoKlad.app"
  EXISTING_LAUNCHER="$EXISTING_APP/Contents/MacOS/SlovoKlad"
  if [[ -d "$EXISTING_APP" && ! -L "$EXISTING_APP" &&
        -f "$EXISTING_APP/Contents/Info.plist" && ! -L "$EXISTING_APP/Contents/Info.plist" &&
        -f "$EXISTING_LAUNCHER" && ! -L "$EXISTING_LAUNCHER" ]] &&
     grep -Fq '<string>org.slovoklad.launcher</string>' "$EXISTING_APP/Contents/Info.plist" &&
     grep -Fq '<key>CFBundleExecutable</key><string>SlovoKlad</string>' "$EXISTING_APP/Contents/Info.plist"; then
    info "An existing SlovoKlad-managed macOS launcher was found; it will be updated."
  else
    fail "A different item already exists at $EXISTING_APP; it will not be overwritten."
  fi
fi
if [[ "$OS" == linux && -e "${XDG_DATA_HOME:-$HOME/.local/share}/applications/slovoklad.desktop" ]]; then
  fail "The desktop launcher already exists; move or remove it before installing."
fi

RESUME_INSTALL=0
INCOMPLETE_BACKUP=""
if [[ -e "$INSTALL_DIR" ]]; then
  if [[ -f "$INSTALL_DIR/.slovoklad-install-marker" &&
        -d "$INSTALL_DIR/.git" &&
        -f "$INSTALL_DIR/app.rb" ]]; then
    CURRENT_BRANCH="$(git -C "$INSTALL_DIR" branch --show-current 2>/dev/null || true)"
    if [[ "$CURRENT_BRANCH" == "$REPO_BRANCH" ]]; then
      RESUME_INSTALL=1
      info "Found an incomplete SlovoKlad installation on branch $REPO_BRANCH; continuing in $INSTALL_DIR."
    else
      INCOMPLETE_BACKUP="$INSTALL_DIR.incomplete-backup-$BACKUP_SUFFIX"
      [[ ! -e "$INCOMPLETE_BACKUP" ]] || fail "Backup path already exists: $INCOMPLETE_BACKUP"
      info "The incomplete checkout uses branch '${CURRENT_BRANCH:-detached}', but '$REPO_BRANCH' is required."
      info "Preserving the existing checkout at $INCOMPLETE_BACKUP before installing the requested branch."
      mv "$INSTALL_DIR" "$INCOMPLETE_BACKUP"
    fi
  else
    fail "Target already exists and is not a recognized incomplete SlovoKlad installation: $INSTALL_DIR. The installer will not overwrite it. Set SLOVOKLAD_INSTALL_DIR to choose another location."
  fi
fi

mkdir -p "$DATA_DIR"
DATA_DIR="$(cd "$DATA_DIR" && pwd -P)"
mkdir -p "$(dirname "$INSTALL_DIR")" "$BIN_DIR" "$FONT_DIR"
if [[ "$RESUME_INSTALL" -eq 1 ]]; then
  info "Reusing the existing application checkout."
else
  info "Cloning SlovoKlad branch '$REPO_BRANCH' into $INSTALL_DIR"
  if ! git clone --depth 1 --single-branch --branch "$REPO_BRANCH" "$REPO_URL" "$INSTALL_DIR"; then
    if [[ -n "$INCOMPLETE_BACKUP" && -d "$INCOMPLETE_BACKUP" && ! -e "$INSTALL_DIR" ]]; then
      mv "$INCOMPLETE_BACKUP" "$INSTALL_DIR"
    fi
    fail "Could not clone SlovoKlad branch '$REPO_BRANCH'. The previous incomplete checkout has been preserved."
  fi
  : > "$INSTALL_DIR/.slovoklad-install-marker"
  if [[ -n "$INCOMPLETE_BACKUP" ]]; then
    info "Previous incomplete checkout preserved at $INCOMPLETE_BACKUP."
  fi
fi

printf '%s\n' "$DATA_DIR" > "$INSTALL_DIR/.slovoklad-data-dir"
printf '%s\n' "$BIN_DIR" > "$INSTALL_DIR/.slovoklad-bin-dir"
printf '%s\n' "$FONT_DIR" > "$INSTALL_DIR/.slovoklad-font-dir"
if [[ "$OS" == linux ]]; then
  printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/applications" > "$INSTALL_DIR/.slovoklad-app-dir"
fi

MISE_BIN="$(command -v mise || true)"
if [[ -n "$MISE_BIN" && ! -x "$MISE_BIN" ]]; then
  MISE_BIN=""
fi
if [[ -z "$MISE_BIN" && -x "$HOME/.local/bin/mise" ]]; then
  MISE_BIN="$HOME/.local/bin/mise"
fi
if [[ -z "$MISE_BIN" ]]; then
  command -v tar >/dev/null || fail "tar is required to install Mise."
  if ! command -v shasum >/dev/null && ! command -v sha256sum >/dev/null; then
    fail "shasum or sha256sum is required to verify the Mise download."
  fi
  info "Installing Mise"
  mkdir -p "$HOME/.local/bin"
  curl --fail --location --silent --show-error https://mise.run |
    MISE_INSTALL_PATH="$HOME/.local/bin/mise" sh
  MISE_BIN="$HOME/.local/bin/mise"
fi
[[ -x "$MISE_BIN" ]] || fail "Mise installation failed."
export PATH="$(dirname "$MISE_BIN"):$PATH"

info "Installing the latest Ruby version requested by SlovoKlad with Mise"
(cd "$INSTALL_DIR" && "$MISE_BIN" install ruby@latest)
(cd "$INSTALL_DIR" && "$MISE_BIN" exec -- ruby -e 'require "rubygems/version"; abort "Ruby 3.2 or newer is required." if Gem::Version.new(RUBY_VERSION) < Gem::Version.new("3.2")')
if ! (cd "$INSTALL_DIR" && "$MISE_BIN" exec -- bundle --version >/dev/null 2>&1); then
  run_with_spinner "Installing Bundler" bash -c 'cd "$1" && "$2" exec -- gem install bundler' _ "$INSTALL_DIR" "$MISE_BIN" || fail "Bundler installation failed."
fi
(
  cd "$INSTALL_DIR"
  export BUNDLE_GEMFILE="$INSTALL_DIR/Gemfile"
  "$MISE_BIN" exec -- bundle config set --local path vendor/bundle
  run_with_spinner "Installing SlovoKlad gems" "$MISE_BIN" exec -- bundle install || fail "Gem installation failed."
)

FONT_MANIFEST="$INSTALL_DIR/.slovoklad-installed-fonts"
: > "$FONT_MANIFEST"

install_official_font() {
  local url="$1" expected="$2" archive="$3"
  local archive_path extract
  archive_path="$(mktemp "$FONT_TMP/victor-mono.XXXXXX")"
  extract="$FONT_TMP/${3%.zip}-extract"
  mkdir -p "$extract"
  if [[ "$url" != https://* ]]; then
    printf 'ERROR: Invalid download URL for %s: %q\n' "$expected" "$url" >&2
    fail "The font download URL was not a valid HTTPS URL."
  fi
  info "Downloading $expected from $url"
  curl --fail --location --silent --show-error --url "$url" -o "$archive_path" ||
    fail "Could not download $archive."
  [[ -s "$archive_path" ]] || fail "The downloaded archive $archive is empty."
  unzip -q "$archive_path" -d "$extract" ||
    fail "Could not extract $archive."
  local font
  font="$(find "$extract" -type f -iname "$expected" -print -quit)"
  [[ -n "$font" ]] || fail "Could not find $expected in $archive."
  if [[ -e "$FONT_DIR/$expected" ]]; then
    info "$expected already exists; skipping."
  else
    cp "$font" "$FONT_DIR/$expected"
    printf '%s\n' "$FONT_DIR/$expected" >> "$FONT_MANIFEST"
  fi
}
info "Installing JetBrains Mono Regular"
JETBRAINS_FONT_TMP="$FONT_TMP/JetBrainsMono-Regular.ttf"
curl --fail --location --silent --show-error \
  "https://raw.githubusercontent.com/JetBrains/JetBrainsMono/master/fonts/ttf/JetBrainsMono-Regular.ttf" \
  -o "$JETBRAINS_FONT_TMP"
if [[ -e "$FONT_DIR/JetBrainsMono-Regular.ttf" ]]; then
  info "JetBrainsMono-Regular.ttf already exists; skipping."
else
  cp "$JETBRAINS_FONT_TMP" "$FONT_DIR/JetBrainsMono-Regular.ttf"
  printf '%s\n' "$FONT_DIR/JetBrainsMono-Regular.ttf" >> "$FONT_MANIFEST"
fi
info "Installing Victor Mono Regular"
install_official_font "https://raw.githubusercontent.com/rubjo/victor-mono/a5d059ff7a098a4c63ca74ab4c9ff8b9876534bf/public/VictorMonoAll.zip" "VictorMono-Regular.ttf" "victor-mono.zip"

install_bloxwap() {
  local archive="$1" expected="$2" extract="$FONT_TMP/${archive%.zip}"
  mkdir -p "$extract"
  curl --fail --location --silent --show-error \
    "https://github.com/bloxwap/font/releases/download/v0.4.0/$archive" \
    -o "$FONT_TMP/$archive"
  unzip -q "$FONT_TMP/$archive" -d "$extract"
  local font
  font="$(find "$extract" -type f -iname "$expected" -print -quit)"
  [[ -n "$font" ]] || fail "Could not find $expected in $archive."
  if [[ -e "$FONT_DIR/$expected" ]]; then
    info "$expected already exists; skipping."
  else
    cp "$font" "$FONT_DIR/$expected"
    printf '%s\n' "$FONT_DIR/$expected" >> "$FONT_MANIFEST"
  fi
}
info "Installing Bloxwap Mono Hebrew and Arabic"
install_bloxwap BloxwapMonoHebrew.zip BloxwapMonoHebrew-Regular.ttf
install_bloxwap BloxwapMonoArabic.zip BloxwapMonoArabic-Regular.ttf

if [[ "$OS" == linux ]] && command -v fc-cache >/dev/null; then
  fc-cache -f "$FONT_DIR"
fi

# Preserve the user's Ghostty config and manage only a clearly marked block.
if command -v ghostty >/dev/null || [[ -n "${GHOSTTY_APP:-}" ]] || [[ -d "$HOME/.config/ghostty" ]]; then
  GHOSTTY_DIR="$HOME/.config/ghostty"
  GHOSTTY_CONFIG="$GHOSTTY_DIR/config"
  mkdir -p "$GHOSTTY_DIR"
  if [[ -f "$GHOSTTY_CONFIG" ]]; then
    cp -p "$GHOSTTY_CONFIG" "$GHOSTTY_CONFIG.slovoklad-backup-$BACKUP_SUFFIX"
  else
    : > "$GHOSTTY_CONFIG"
  fi
  if ! grep -q '^# >>> SLOVOKLAD MANAGED SETTINGS >>>$' "$GHOSTTY_CONFIG"; then
    {
      printf '\n# >>> SLOVOKLAD MANAGED SETTINGS >>>\n'
      printf 'mouse-shift-capture = true\n'
      printf 'font-family = "JetBrains Mono"\n'
      printf 'font-family = "Victor Mono"\n'
      printf 'font-family = "Bloxwap Mono Hebrew"\n'
      printf 'font-family = "Bloxwap Mono Arabic"\n'
      if [[ "$OS" == macos ]]; then
        printf 'macos-option-as-alt = left\n'
      fi
      cat <<'GHOSTTY'
keybind = super+a=csi:97;6u
keybind = ctrl+shift+a=csi:97;6u
keybind = super+c=text:\x03
keybind = super+v=text:\x16
keybind = super+shift+c=copy_to_clipboard
keybind = super+shift+v=paste_from_clipboard
keybind = super+x=text:\x18
keybind = super+z=text:\x1a
keybind = super+shift+z=text:\x19
keybind = ctrl+shift+z=csi:122;6u
keybind = super+backspace=text:\x15
keybind = super+shift+backspace=text:\x15
keybind = alt+delete=esc:d
keybind = super+up=csi:H
keybind = super+down=csi:F
keybind = super+left=csi:H
keybind = super+right=csi:F
keybind = shift+page_up=csi:5;2~
keybind = shift+page_down=csi:6;2~
keybind = super+shift+up=csi:1;10H
keybind = super+shift+down=csi:1;10F
keybind = super+shift+left=csi:1;10H
keybind = super+shift+right=csi:1;10F
keybind = super+f=text:\x06
keybind = super+r=text:\x08
keybind = super+shift+f=text:\x08
keybind = ctrl+shift+f=csi:102;6u
keybind = super+g=text:n
keybind = super+shift+g=text:N
keybind = ctrl+shift+l=csi:108;6u
keybind = ctrl+shift+b=csi:98;6u
keybind = super+physical:one=esc:1
keybind = super+physical:two=esc:2
keybind = super+physical:three=esc:3
keybind = super+physical:four=esc:4
keybind = super+physical:five=esc:5
keybind = ctrl+quote=text:\u{0301}
# <<< SLOVOKLAD MANAGED SETTINGS <<<
GHOSTTY
    } >> "$GHOSTTY_CONFIG"
    info "Added SlovoKlad Ghostty settings and keybindings."
  else
    info "SlovoKlad Ghostty settings already exist; skipping."
  fi
fi

if [[ "$OS" == macos ]]; then
  FRIBIDI_LIB_DIR="$(pkg-config --variable=libdir fribidi 2>/dev/null || true)"
  [[ -n "$FRIBIDI_LIB_DIR" ]] || FRIBIDI_LIB_DIR="$(brew --prefix fribidi)/lib"
  printf '%s\n' "$FRIBIDI_LIB_DIR" > "$INSTALL_DIR/.slovoklad-fribidi-lib-dir"
fi

mkdir -p "$BIN_DIR"
cat > "$BIN_DIR/slovoklad" <<LAUNCHER
#!/usr/bin/env bash
cd "$INSTALL_DIR"
export BUNDLE_GEMFILE="$INSTALL_DIR/Gemfile"
if [[ -f "$INSTALL_DIR/.slovoklad-fribidi-lib-dir" ]]; then
  FRIBIDI_LIB_DIR="\$(cat "$INSTALL_DIR/.slovoklad-fribidi-lib-dir")"
  export DYLD_FALLBACK_LIBRARY_PATH="\$FRIBIDI_LIB_DIR"
fi
exec "$MISE_BIN" exec -- bundle exec ruby -C "$DATA_DIR" "$INSTALL_DIR/app.rb" "\$@"
LAUNCHER
chmod +x "$BIN_DIR/slovoklad"

info "Installed source: $INSTALL_DIR"
info "Launcher: $BIN_DIR/slovoklad"
info "Data folder: $DATA_DIR"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    for profile in "$HOME/.profile" "$HOME/.zprofile" "$HOME/.bashrc"; do
      touch "$profile"
      grep -Fq "export PATH=\"$BIN_DIR:" "$profile" || printf '\n# SlovoKlad launcher\nexport PATH="%s:$PATH"\n' "$BIN_DIR" >> "$profile"
    done
    warn "Added $BIN_DIR to common shell profiles. Open a new terminal session."
    ;;
esac

if [[ "$OS" == linux ]]; then
  APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
  mkdir -p "$APP_DIR"
  if command -v ghostty >/dev/null; then
    cat > "$APP_DIR/slovoklad.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=SlovoKlad
Comment=Launch SlovoKlad in Ghostty
Exec=ghostty --working-directory="$DATA_DIR" -e "$BIN_DIR/slovoklad"
Terminal=false
Categories=Education;Utility;
DESKTOP
  else
    cat > "$APP_DIR/slovoklad.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=SlovoKlad
Comment=Launch SlovoKlad in the default terminal
Exec="$BIN_DIR/slovoklad"
Terminal=true
Categories=Education;Utility;
DESKTOP
  fi
  chmod 644 "$APP_DIR/slovoklad.desktop"
  info "Desktop launcher: $APP_DIR/slovoklad.desktop"
else
  APP_BUNDLE="$HOME/Applications/SlovoKlad.app"
  mkdir -p "$APP_BUNDLE/Contents/MacOS"
  cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>SlovoKlad</string>
<key>CFBundleIdentifier</key><string>org.slovoklad.launcher</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>SlovoKlad</string>
</dict></plist>
PLIST
  cat > "$APP_BUNDLE/Contents/MacOS/SlovoKlad" <<LAUNCHER
#!/bin/bash
case "$TERMINAL_CHOICE" in
  ghostty)
    open -a "${GHOSTTY_APP:-/Applications/Ghostty.app}" --args --working-directory="$DATA_DIR" -e "$BIN_DIR/slovoklad"
    ;;
  iterm)
    osascript - "$DATA_DIR" "$BIN_DIR/slovoklad" <<'APPLESCRIPT'
on run argv
  set shellCommand to "cd " & quoted form of (item 1 of argv) & " && " & quoted form of (item 2 of argv)
  tell application "iTerm" to create window with profile "SlovoKlad" command shellCommand
  tell application "iTerm" to activate
end run
APPLESCRIPT
    ;;
  *)
    echo "No supported terminal was selected." >&2
    exit 1
    ;;
esac
LAUNCHER
  chmod +x "$APP_BUNDLE/Contents/MacOS/SlovoKlad"
  info "macOS app launcher: $APP_BUNDLE (terminal: $TERMINAL_CHOICE)"
  if [[ "$TERMINAL_CHOICE" == iterm ]]; then
    if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-}" != dumb ]]; then
      cyan=
  fi
fi
if [[ "$OS" == macos ]]; then
  ITERM_PROFILE_DIR="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
  ITERM_PROFILE_FILE="$ITERM_PROFILE_DIR/com.ikuyu.slovoklad.json"
  ITERM_PROFILE_BACKUP_DIR="$HOME/Library/Application Support/iTerm2/SlovoKladProfileBackups"
  mkdir -p "$ITERM_PROFILE_DIR" "$ITERM_PROFILE_BACKUP_DIR"
  if [[ -e "$ITERM_PROFILE_FILE" ]]; then
    cp -p "$ITERM_PROFILE_FILE" "$ITERM_PROFILE_BACKUP_DIR/com.ikuyu.slovoklad.json.pre-install-$BACKUP_SUFFIX"
    info "Existing SlovoKlad iTerm2 profile found; backed it up before updating."
  fi
  [[ -f "$INSTALL_DIR/SlovoKlad.itermprofile.json" ]] || fail "The SlovoKlad iTerm2 profile is missing from $INSTALL_DIR. Check that the installer and application checkout use the same branch ($REPO_BRANCH)."
  cp "$INSTALL_DIR/SlovoKlad.itermprofile.json" "$ITERM_PROFILE_FILE"
  printf '%s\n' "$ITERM_PROFILE_FILE" > "$INSTALL_DIR/.slovoklad-iterm-profile-path"
  info "Installed the SlovoKlad iTerm2 profile for future use. iTerm2 will load it automatically when installed."
fi

warn "See INSTALL.md for remaining font prerequisites and terminal-specific instructions."
info "Restart your terminal before testing."
\\033[36m'
      yellow=
  fi
fi
if [[ "$OS" == macos ]]; then
  ITERM_PROFILE_DIR="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
  ITERM_PROFILE_FILE="$ITERM_PROFILE_DIR/com.ikuyu.slovoklad.json"
  ITERM_PROFILE_BACKUP_DIR="$HOME/Library/Application Support/iTerm2/SlovoKladProfileBackups"
  mkdir -p "$ITERM_PROFILE_DIR" "$ITERM_PROFILE_BACKUP_DIR"
  if [[ -e "$ITERM_PROFILE_FILE" ]]; then
    cp -p "$ITERM_PROFILE_FILE" "$ITERM_PROFILE_BACKUP_DIR/com.ikuyu.slovoklad.json.pre-install-$BACKUP_SUFFIX"
    info "Existing SlovoKlad iTerm2 profile found; backed it up before updating."
  fi
  [[ -f "$INSTALL_DIR/SlovoKlad.itermprofile.json" ]] || fail "The SlovoKlad iTerm2 profile is missing from $INSTALL_DIR. Check that the installer and application checkout use the same branch ($REPO_BRANCH)."
  cp "$INSTALL_DIR/SlovoKlad.itermprofile.json" "$ITERM_PROFILE_FILE"
  printf '%s\n' "$ITERM_PROFILE_FILE" > "$INSTALL_DIR/.slovoklad-iterm-profile-path"
  info "Installed the SlovoKlad iTerm2 profile for future use. iTerm2 will load it automatically when installed."
fi

warn "See INSTALL.md for remaining font prerequisites and terminal-specific instructions."
info "Restart your terminal before testing."
\\033[33m'
      reset=
  fi
fi
if [[ "$OS" == macos ]]; then
  ITERM_PROFILE_DIR="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
  ITERM_PROFILE_FILE="$ITERM_PROFILE_DIR/com.ikuyu.slovoklad.json"
  ITERM_PROFILE_BACKUP_DIR="$HOME/Library/Application Support/iTerm2/SlovoKladProfileBackups"
  mkdir -p "$ITERM_PROFILE_DIR" "$ITERM_PROFILE_BACKUP_DIR"
  if [[ -e "$ITERM_PROFILE_FILE" ]]; then
    cp -p "$ITERM_PROFILE_FILE" "$ITERM_PROFILE_BACKUP_DIR/com.ikuyu.slovoklad.json.pre-install-$BACKUP_SUFFIX"
    info "Existing SlovoKlad iTerm2 profile found; backed it up before updating."
  fi
  [[ -f "$INSTALL_DIR/SlovoKlad.itermprofile.json" ]] || fail "The SlovoKlad iTerm2 profile is missing from $INSTALL_DIR. Check that the installer and application checkout use the same branch ($REPO_BRANCH)."
  cp "$INSTALL_DIR/SlovoKlad.itermprofile.json" "$ITERM_PROFILE_FILE"
  printf '%s\n' "$ITERM_PROFILE_FILE" > "$INSTALL_DIR/.slovoklad-iterm-profile-path"
  info "Installed the SlovoKlad iTerm2 profile for future use. iTerm2 will load it automatically when installed."
fi

warn "See INSTALL.md for remaining font prerequisites and terminal-specific instructions."
info "Restart your terminal before testing."
\\033[0m'
    else
      cyan=''
      yellow=''
      reset=''
    fi
    printf '\\n%sThe SlovoKlad profile includes its fonts, Unicode exceptions, and key mappings.%s\\n' "$cyan" "$reset"
    printf '  %sIn iTerm2, enable both right-click and Control-click reporting to apps under Settings > Pointer.%s\\n' "$yellow" "$reset"
    printf '  %sCommand+1 through Command+5 are SlovoKlad shortcuts in this profile, not tab-switching shortcuts.%s\\n' "$yellow" "$reset"
    printf '  %sFull instructions:%s INSTALL.md\\n' "$cyan" "$reset"
  fi
fi
if [[ "$OS" == macos ]]; then
  ITERM_PROFILE_DIR="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
  ITERM_PROFILE_FILE="$ITERM_PROFILE_DIR/com.ikuyu.slovoklad.json"
  ITERM_PROFILE_BACKUP_DIR="$HOME/Library/Application Support/iTerm2/SlovoKladProfileBackups"
  mkdir -p "$ITERM_PROFILE_DIR" "$ITERM_PROFILE_BACKUP_DIR"
  if [[ -e "$ITERM_PROFILE_FILE" ]]; then
    cp -p "$ITERM_PROFILE_FILE" "$ITERM_PROFILE_BACKUP_DIR/com.ikuyu.slovoklad.json.pre-install-$BACKUP_SUFFIX"
    info "Existing SlovoKlad iTerm2 profile found; backed it up before updating."
  fi
  [[ -f "$INSTALL_DIR/SlovoKlad.itermprofile.json" ]] || fail "The SlovoKlad iTerm2 profile is missing from $INSTALL_DIR. Check that the installer and application checkout use the same branch ($REPO_BRANCH)."
  cp "$INSTALL_DIR/SlovoKlad.itermprofile.json" "$ITERM_PROFILE_FILE"
  printf '%s\n' "$ITERM_PROFILE_FILE" > "$INSTALL_DIR/.slovoklad-iterm-profile-path"
  info "Installed the SlovoKlad iTerm2 profile for future use. iTerm2 will load it automatically when installed."
fi

warn "See INSTALL.md for remaining font prerequisites and terminal-specific instructions."
info "Restart your terminal before testing."
