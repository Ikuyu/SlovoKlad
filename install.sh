#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/Ikuyu/SlovoKlad.git"
REPO_BRANCH="${SLOVOKLAD_BRANCH:-main}"
INSTALL_DIR="${SLOVOKLAD_INSTALL_DIR:-$HOME/.local/share/slovoklad}"
BIN_DIR="${SLOVOKLAD_BIN_DIR:-$HOME/.local/bin}"
FONT_TMP="$(mktemp -d)"
BACKUP_SUFFIX="$(date +%Y%m%d-%H%M%S)"
trap 'rm -rf "$FONT_TMP"; [[ -z "${PACKAGE_TMP:-}" ]] || rm -f "$PACKAGE_TMP"' EXIT

info() { printf '%s\n' "$*"; }
warn() {
  if [[ -t 2 && -z "${NO_COLOR:-}" && "${TERM:-}" != dumb ]]; then
    printf '\033[33mWARNING:\033[39m %s\n' "$*" >&2
  else
    printf 'WARNING: %s\n' "$*" >&2
  fi
}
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
      printf '%s %s: ' "$prompt" "$choices" >&2
      answer=''
      IFS= read -r -s -n 1 answer || true
      printf '\n' >&2
      answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
      if [[ -z "$answer" ]]; then
        if [[ -n "$default" ]]; then answer="$default"; else continue; fi
      fi
      allowed="${choices//[^[:alnum:]]/}"
      allowed="$(printf '%s' "$allowed" | tr '[:upper:]' '[:lower:]')"
      if [[ -n "$answer" && "$allowed" == *"$answer"* ]]; then REPLY="$answer"; return 0; fi
      printf 'Please press one of the displayed keys.\n' >&2
    done
  else
    IFS= read -r answer || true
    answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
    [[ -z "$answer" && -n "$default" ]] && answer="$default"
    REPLY="$answer"
  fi
}
ask_to_install() {
  local prompt="$1" answer
  [[ -t 0 ]] || fail "$prompt Run the installer interactively to approve dependency installation."
  read_key_choice "$prompt" '[Y/n]' 'y'
  answer="$REPLY"
  [[ "$answer" == y ]] || fail "Dependency installation was declined."
}

INSTALL_MODE=source
if [[ -n "${SLOVOKLAD_INSTALL_MODE:-}" ]]; then
  INSTALL_MODE_INPUT="$(printf '%s' "$SLOVOKLAD_INSTALL_MODE" | tr '[:upper:]' '[:lower:]')"
  case "$INSTALL_MODE_INPUT" in
    standalone|2) INSTALL_MODE=standalone ;;
    source|1) INSTALL_MODE=source ;;
    *) fail "SLOVOKLAD_INSTALL_MODE must be 'standalone' or 'source'." ;;
  esac
elif [[ -t 0 ]]; then
  info "Choose an installation method for SlovoKlad:"
  info "[1] Ruby environment and Git repository (recommended)"
  info "[2] Standalone executable (ready to run)"
  read_key_choice "Select an option" '[1/2]' ''
  INSTALL_ANSWER="$REPLY"
  case "$INSTALL_ANSWER" in
    1) INSTALL_MODE=source ;;
    2) INSTALL_MODE=standalone ;;
    *) fail "Choose 1 for the Ruby + Git installation or 2 for standalone." ;;
  esac
else
  info "Non-interactive install: using Ruby + Git. Set SLOVOKLAD_INSTALL_MODE=standalone to choose standalone."
fi

run_as_root() {
  if [[ "$EUID" -eq 0 ]]; then "$@"
  elif command -v sudo >/dev/null 2>&1; then sudo "$@"
  else fail "Administrator privileges are required to install system dependencies (sudo not found)."; fi
}

ensure_ghostty_installed() {
  [[ "$OS" == linux ]] || return 0
  command -v ghostty >/dev/null 2>&1 && return 0

  local os_id os_like ubuntu_codename
  os_id="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID:-}")"
  os_like="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID_LIKE:-}")"
  ubuntu_codename="$(. /etc/os-release 2>/dev/null; printf '%s' "${UBUNTU_CODENAME:-}")"

  case "$os_id" in
    ubuntu)
      ask_to_install "Ghostty is required on Linux but is not installed. Install it now? The installer will use Ubuntu's repository when available, otherwise the Ghostty community PPA."
      run_as_root apt-get update
      if apt-cache policy ghostty 2>/dev/null | grep -Eq 'Candidate: [^ (]'; then
        run_as_root apt-get install -y ghostty
      else
        if ! command -v add-apt-repository >/dev/null 2>&1; then
          run_as_root apt-get install -y software-properties-common
        fi
        run_as_root add-apt-repository -y ppa:mkasberg/ghostty-ubuntu
        run_as_root apt-get update
        run_as_root apt-get install -y ghostty
      fi
      ;;
    debian)
      ask_to_install "Ghostty is required on Linux but is not installed. Run the Ghostty community Debian package installer?"
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/mkasberg/ghostty-ubuntu/HEAD/install.sh)"
      ;;
    linuxmint)
      ask_to_install "Ghostty is required on Linux but is not installed. Run the Ghostty community installer, which detects the Linux Mint base release and selects a compatible package?"
      command -v curl >/dev/null 2>&1 || fail "curl is required to download the Ghostty community installer."
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/mkasberg/ghostty-ubuntu/HEAD/install.sh)"
      ;;
    fedora)
      ask_to_install "Ghostty is required on Linux but is not installed. Enable the Fedora COPR package source and install Ghostty?"
      run_as_root dnf -y install dnf-plugins-core
      run_as_root dnf -y copr enable scottames/ghostty
      run_as_root dnf -y install ghostty
      ;;
    opensuse-tumbleweed|opensuse-leap|opensuse)
      ask_to_install "Ghostty is required on Linux but is not installed. Install it from the openSUSE repositories?"
      run_as_root zypper --non-interactive refresh
      run_as_root zypper --non-interactive install ghostty
      ;;
    arch|manjaro)
      ask_to_install "Ghostty is required on Linux but is not installed. Install it from the Arch package repositories?"
      run_as_root pacman -Sy --needed --noconfirm ghostty
      ;;
    *)
      case " $os_id $os_like " in
        *" fedora "*) fail "Ghostty is required. This Fedora-derived distribution is not covered by the automatic installer; see https://ghostty.org/docs/install/binary." ;;
        *" debian "*) fail "Ghostty is required. This Debian-derived distribution is not covered by the automatic installer; see https://ghostty.org/docs/install/binary." ;;
        *) fail "Ghostty is required, but automatic installation is not configured for this Linux distribution ($os_id). See https://ghostty.org/docs/install/binary." ;;
      esac
      ;;
  esac

  command -v ghostty >/dev/null 2>&1 || fail "Ghostty installation did not complete successfully. Install it manually using https://ghostty.org/docs/install/binary."
  info "Ghostty is installed."
}

ensure_ghostty_installed

ensure_clipboard_dependency() {
  [[ "$OS" == linux ]] || return 0

  local wayland_session=0
  if [[ -n "${WAYLAND_DISPLAY:-}" || "${XDG_SESSION_TYPE:-}" == wayland ]]; then
    wayland_session=1
  fi

  clipboard_backend_available() {
    if [[ "$wayland_session" -eq 1 ]]; then
      command -v wl-copy >/dev/null 2>&1 &&
        command -v wl-paste >/dev/null 2>&1
    else
      command -v xsel >/dev/null 2>&1 ||
        command -v xclip >/dev/null 2>&1
    fi
  }

  clipboard_backend_available && return 0

  local os_id os_like manager
  local -a packages
  os_id="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID:-}")"
  os_like="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID_LIKE:-}")"
  case " $os_id $os_like " in
    *" debian "*|*" ubuntu "*|*" linuxmint "*)
      manager=apt-get
      packages=(xclip xsel wl-clipboard)
      ;;
    *" fedora "*|*" rhel "*|*" centos "*)
      manager=dnf
      packages=(xclip xsel wl-clipboard)
      ;;
    *" opensuse "*|*" opensuse-"*|*" suse "*)
      manager=zypper
      packages=(xclip xsel wl-clipboard)
      ;;
    *" arch "*|*" manjaro "*)
      manager=pacman
      packages=(xclip xsel wl-clipboard)
      ;;
    *)
      fail "A clipboard helper for the active display session is required, but automatic installation is not configured for this Linux distribution ($os_id)."
      ;;
  esac

  if [[ "$wayland_session" -eq 1 ]]; then
    ask_to_install "SlovoKlad needs wl-copy and wl-paste for this Wayland session. Install xclip, xsel, and wl-clipboard using $manager?"
  else
    ask_to_install "SlovoKlad needs xsel or xclip for this X11 session. Install xclip, xsel, and wl-clipboard using $manager?"
  fi
  case "$manager" in
    apt-get) run_as_root apt-get update; run_as_root apt-get install -y "${packages[@]}" ;;
    dnf) run_as_root dnf install -y "${packages[@]}" ;;
    zypper) run_as_root zypper --non-interactive install "${packages[@]}" ;;
    pacman) run_as_root pacman -S --needed --noconfirm "${packages[@]}" ;;
  esac

  clipboard_backend_available || fail "Clipboard helper installation did not provide the commands required by the active display session."
  info "Clipboard support is installed."
}

ensure_clipboard_dependency

ensure_git_installed() {
  [[ "$INSTALL_MODE" == source ]] || return 0
  command -v git >/dev/null 2>&1 && return 0
  if [[ "$OS" == macos ]]; then
    fail "Git is required for the Ruby + Git installation. Install it with Xcode Command Line Tools (xcode-select --install) or Homebrew (brew install git), then rerun the installer."
  fi

  local os_id os_like manager
  os_id="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID:-}")"
  os_like="$(. /etc/os-release 2>/dev/null; printf '%s' "${ID_LIKE:-}")"
  case " $os_id $os_like " in
    *" fedora "*|*" rhel "*|*" centos "*) manager=dnf ;;
    *" opensuse "*|*" opensuse-"*|*" suse "*) manager=zypper ;;
    *" debian "*|*" ubuntu "*|*" linuxmint "*) manager=apt-get ;;
    *" arch "*|*" manjaro "*) manager=pacman ;;
    *) fail "Git is required for the Ruby + Git installation, but this Linux distribution ($os_id) is not supported for automatic Git installation. Install Git with your package manager and rerun the installer." ;;
  esac

  ask_to_install "Git is required for the Ruby + Git installation but is not installed. Install it using $manager now?"
  case "$manager" in
    apt-get) run_as_root apt-get update; run_as_root apt-get install -y git ;;
    dnf) run_as_root dnf install -y git ;;
    zypper) run_as_root zypper --non-interactive install git ;;
    pacman) run_as_root pacman -S --needed --noconfirm git ;;
  esac

  command -v git >/dev/null 2>&1 || fail "Git installation did not complete successfully."
  info "Git is installed."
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
    *" fedora "*|*" rhel "*|*" centos "*) manager=dnf; packages=(gcc make pkgconf-pkg-config fribidi-devel libffi-devel) ;;
    *" opensuse "*|*" opensuse-"*|*" suse "*) manager=zypper; packages=(gcc make pkg-config fribidi-devel libffi-devel) ;;
    *" debian "*|*" ubuntu "*|*" linuxmint "*) manager=apt-get; packages=(build-essential pkg-config libfribidi-dev libffi-dev) ;;
    *" arch "*|*" manjaro "*) manager=pacman; packages=(base-devel pkgconf fribidi libffi) ;;
    *) fail "Unsupported Linux distribution ($os_id). Install a C compiler, make, pkg-config, and the GNU FriBidi and libffi development packages, then rerun the installer." ;;
  esac
  local need_install=0
  command -v cc >/dev/null 2>&1 || need_install=1
  command -v make >/dev/null 2>&1 || need_install=1
  if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --exists fribidi; then need_install=1; fi
  if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --exists libffi; then need_install=1; fi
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
  pkg-config --exists libffi || fail "libffi development files are still unavailable after dependency installation."
}
ensure_git_installed
if [[ "$INSTALL_MODE" == source ]]; then ensure_native_dependencies; fi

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

for cmd in curl unzip; do
  command -v "$cmd" >/dev/null || fail "$cmd is required; install it and retry."
done
TERMINAL_CHOICE=terminal
if [[ "$OS" == macos ]]; then
  DEFAULT_TERMINAL_CHOICE=i
  EXISTING_LAUNCHER="/Applications/SlovoKlad.app/Contents/MacOS/SlovoKlad"
  if [[ -f "$EXISTING_LAUNCHER" ]]; then
    if grep -Fq 'case "ghostty" in' "$EXISTING_LAUNCHER"; then DEFAULT_TERMINAL_CHOICE=g
    elif grep -Fq 'case "iterm" in' "$EXISTING_LAUNCHER"; then DEFAULT_TERMINAL_CHOICE=i
    fi
  fi
  read_key_choice "Choose the terminal for the SlovoKlad launcher: Ghostty [g] / iTerm2 [i]" '[g/i]' "$DEFAULT_TERMINAL_CHOICE"
  TERMINAL_ANSWER="$REPLY"
  case "$TERMINAL_ANSWER" in
    g) TERMINAL_CHOICE=ghostty ;;
    i) TERMINAL_CHOICE=iterm ;;
  esac
fi

if [[ "$OS" == macos && -e "/Applications/SlovoKlad.app" ]]; then
  EXISTING_APP="/Applications/SlovoKlad.app"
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
  EXISTING_DESKTOP="${XDG_DATA_HOME:-$HOME/.local/share}/applications/slovoklad.desktop"
  if [[ -f "$EXISTING_DESKTOP" && ! -L "$EXISTING_DESKTOP" ]] &&
     grep -Fq 'Name=SlovoKlad' "$EXISTING_DESKTOP" &&
     grep -Fq 'Exec=ghostty ' "$EXISTING_DESKTOP" &&
     grep -Fq "$BIN_DIR/slovoklad" "$EXISTING_DESKTOP"; then
    info "An existing SlovoKlad desktop launcher was found; it will be updated."
  else
    fail "A different item already exists at $EXISTING_DESKTOP; it will not be overwritten."
  fi
fi

RESUME_INSTALL=0
INCOMPLETE_BACKUP=""
if [[ -e "$INSTALL_DIR" ]]; then
  if [[ "$INSTALL_MODE" == source &&
        -f "$INSTALL_DIR/.slovoklad-install-marker" &&
        -d "$INSTALL_DIR/.git" && -f "$INSTALL_DIR/app.rb" ]]; then
    CURRENT_BRANCH="$(git -C "$INSTALL_DIR" branch --show-current 2>/dev/null || true)"
    if [[ "$CURRENT_BRANCH" == "$REPO_BRANCH" ]]; then
      RESUME_INSTALL=1
      info "Found an incomplete source installation on branch $REPO_BRANCH; continuing."
    else
      INCOMPLETE_BACKUP="$INSTALL_DIR.incomplete-backup-$BACKUP_SUFFIX"
      [[ ! -e "$INCOMPLETE_BACKUP" ]] || fail "Backup path already exists: $INCOMPLETE_BACKUP"
      info "Preserving the incomplete checkout at $INCOMPLETE_BACKUP."
      mv "$INSTALL_DIR" "$INCOMPLETE_BACKUP"
    fi
  elif [[ "$INSTALL_MODE" == standalone &&
          -f "$INSTALL_DIR/.slovoklad-install-marker" &&
          -f "$INSTALL_DIR/.slovoklad-install-mode" &&
          "$(cat "$INSTALL_DIR/.slovoklad-install-mode")" == standalone &&
          -f "$INSTALL_DIR/slovoklad" ]]; then
    RESUME_INSTALL=1
    info "Updating the existing standalone installation in $INSTALL_DIR."
  else
    fail "Target already exists and is not a recognized installation of the selected type: $INSTALL_DIR. The installer will not overwrite it."
  fi
fi

mkdir -p "$DATA_DIR"
DATA_DIR="$(cd "$DATA_DIR" && pwd -P)"
mkdir -p "$(dirname "$INSTALL_DIR")" "$BIN_DIR" "$FONT_DIR"
if [[ "$INSTALL_MODE" == source ]]; then
  if [[ "$RESUME_INSTALL" -eq 1 ]]; then
    info "Reusing the existing source checkout."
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
else
  case "$OS:$(uname -m)" in
    macos:x86_64) RELEASE_ASSET=slovoklad-macos-x86_64 ;;
    macos:arm64|macos:aarch64) RELEASE_ASSET=slovoklad-macos-arm64 ;;
    linux:x86_64|linux:amd64) RELEASE_ASSET=slovoklad-linux-x86_64 ;;
    linux:aarch64|linux:arm64) RELEASE_ASSET=slovoklad-linux-aarch64 ;;
    *) fail "No standalone release asset is available for $OS/$(uname -m)." ;;
  esac
  PACKAGE_TMP="$FONT_TMP/slovoklad-download.tmp"
  info "Downloading standalone executable ($RELEASE_ASSET)"
  curl --fail --location --silent --show-error "https://github.com/Ikuyu/SlovoKlad/releases/latest/download/$RELEASE_ASSET" -o "$PACKAGE_TMP" ||
    fail "Could not download the standalone executable."
  [[ -s "$PACKAGE_TMP" ]] || fail "The downloaded standalone executable is empty."
  chmod 755 "$PACKAGE_TMP"
  mkdir -p "$INSTALL_DIR/assets"
  mv -f "$PACKAGE_TMP" "$INSTALL_DIR/slovoklad"
  : > "$INSTALL_DIR/.slovoklad-install-marker"
  printf '%s\n' "$INSTALL_MODE" > "$INSTALL_DIR/.slovoklad-install-mode"
  for asset_path in assets/logo.png SlovoKlad.itermprofile.json example.json integrations/iterm2/slovoklad_font.py; do
    mkdir -p "$INSTALL_DIR/$(dirname "$asset_path")"
    curl --fail --location --silent --show-error "https://raw.githubusercontent.com/Ikuyu/SlovoKlad/$REPO_BRANCH/$asset_path" -o "$INSTALL_DIR/$asset_path" ||
      fail "Could not download shared integration file: $asset_path"
  done
  : > "$INSTALL_DIR/.slovoklad-install-marker"
fi
printf '%s\n' "$INSTALL_MODE" > "$INSTALL_DIR/.slovoklad-install-mode"

# Seed the selected data folder with the example dataset without overwriting user data.
if [[ ! -e "$DATA_DIR/example.json" ]]; then
  [[ -f "$INSTALL_DIR/example.json" ]] || fail "The example dataset is missing from $INSTALL_DIR."
  cp "$INSTALL_DIR/example.json" "$DATA_DIR/example.json"
  info "Installed example dataset: $DATA_DIR/example.json"
else
  info "Existing example dataset preserved: $DATA_DIR/example.json"
fi

printf '%s\n' "$DATA_DIR" > "$INSTALL_DIR/.slovoklad-data-dir"
printf '%s\n' "$BIN_DIR" > "$INSTALL_DIR/.slovoklad-bin-dir"
printf '%s\n' "$FONT_DIR" > "$INSTALL_DIR/.slovoklad-font-dir"
if [[ "$OS" == linux ]]; then
  printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/applications" > "$INSTALL_DIR/.slovoklad-app-dir"
fi

MISE_BIN=""
if [[ "$INSTALL_MODE" == source ]]; then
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

RUBY_VERSION=4.0.10
export MISE_RUBY_VERSION="$RUBY_VERSION"
info "Installing Ruby $RUBY_VERSION with Mise"
(cd "$INSTALL_DIR" && "$MISE_BIN" install "ruby@$RUBY_VERSION")
(cd "$INSTALL_DIR" && "$MISE_BIN" exec -- ruby -e 'abort "Ruby #{ENV.fetch("MISE_RUBY_VERSION")} is required; found #{RUBY_VERSION}." unless RUBY_VERSION == ENV.fetch("MISE_RUBY_VERSION")')
if ! (cd "$INSTALL_DIR" && "$MISE_BIN" exec -- bundle --version >/dev/null 2>&1); then
  run_with_spinner "Installing Bundler" bash -c 'cd "$1" && "$2" exec -- gem install bundler' _ "$INSTALL_DIR" "$MISE_BIN" || fail "Bundler installation failed."
fi
(
  cd "$INSTALL_DIR"
  export BUNDLE_GEMFILE="$INSTALL_DIR/Gemfile"
  "$MISE_BIN" exec -- bundle config set --local path vendor/bundle
  run_with_spinner "Installing SlovoKlad gems" "$MISE_BIN" exec -- bundle install || fail "Gem installation failed."
)

fi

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
  local archive="$1" expected="$2" extract
  extract="$FONT_TMP/${archive%.zip}"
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
# Ghostty 1.2.3+ uses config.ghostty; the legacy config file is loaded first.
if command -v ghostty >/dev/null || [[ -n "${GHOSTTY_APP:-}" ]] || [[ -d "$HOME/.config/ghostty" ]]; then
  GHOSTTY_DIR="$HOME/.config/ghostty"
  GHOSTTY_CONFIG="$GHOSTTY_DIR/config.ghostty"
  LEGACY_GHOSTTY_CONFIG="$GHOSTTY_DIR/config"
  MANAGED_START='# >>> SLOVOKLAD MANAGED SETTINGS >>>'
  MANAGED_END='# <<< SLOVOKLAD MANAGED SETTINGS <<<'
  mkdir -p "$GHOSTTY_DIR"

  [[ ! -f "$GHOSTTY_CONFIG" ]] || cp -p "$GHOSTTY_CONFIG" "$GHOSTTY_CONFIG.slovoklad-backup-$BACKUP_SUFFIX"
  if [[ -f "$LEGACY_GHOSTTY_CONFIG" ]] &&
     grep -qF "$MANAGED_START" "$LEGACY_GHOSTTY_CONFIG" &&
     grep -qF "$MANAGED_END" "$LEGACY_GHOSTTY_CONFIG"; then
    cp -p "$LEGACY_GHOSTTY_CONFIG" "$LEGACY_GHOSTTY_CONFIG.slovoklad-backup-$BACKUP_SUFFIX"
    LEGACY_BLOCK_TMP="$FONT_TMP/ghostty-legacy-managed-block"
    LEGACY_CLEAN_TMP="$FONT_TMP/ghostty-legacy-clean"
    awk -v start="$MANAGED_START" -v end="$MANAGED_END" '
      $0 == start { capture=1 }
      capture { print }
      $0 == end { capture=0 }
    ' "$LEGACY_GHOSTTY_CONFIG" > "$LEGACY_BLOCK_TMP"
    awk -v start="$MANAGED_START" -v end="$MANAGED_END" '
      $0 == start { skip=1; next }
      skip && $0 == end { skip=0; next }
      !skip { print }
    ' "$LEGACY_GHOSTTY_CONFIG" > "$LEGACY_CLEAN_TMP"
    mv "$LEGACY_CLEAN_TMP" "$LEGACY_GHOSTTY_CONFIG"
    # Replace only the installer-managed block; preserve all personal settings.
  if grep -qF "$MANAGED_START" "$GHOSTTY_CONFIG" 2>/dev/null; then
    GHOSTTY_CLEAN_TMP="$FONT_TMP/ghostty-config-clean"
    awk -v start="$MANAGED_START" -v end="$MANAGED_END" '
      $0 == start { skip=1; next }
      skip && $0 == end { skip=0; next }
      !skip { print }
    ' "$GHOSTTY_CONFIG" > "$GHOSTTY_CLEAN_TMP"
    mv "$GHOSTTY_CLEAN_TMP" "$GHOSTTY_CONFIG"
  fi

  {
    printf '\\n%s\\n' "$MANAGED_START"
    printf 'mouse-shift-capture = true\\n'
    printf 'font-family = "JetBrains Mono"\\n'
    printf 'font-family = "Victor Mono"\\n'
    printf 'font-family = "Bloxwap Mono Hebrew"\\n'
    printf 'font-family = "Bloxwap Mono Arabic"\\n'
    printf 'font-family-italic = "Victor Mono"\\n'
    printf 'font-style-italic = "Italic"\\n'
    printf 'font-style = "Regular"\\n'
    if [[ "$OS" == macos ]]; then
      printf 'macos-option-as-alt = left\\n'
    fi
    if [[ "$OS" == linux ]]; then
      cat <<'GHOSTTY' | awk '!/^keybind = super\\+/'
keybind = super+a=csi:97;6u
keybind = ctrl+shift+a=csi:97;6u
keybind = super+c=text:\\x03
keybind = super+v=text:\\x16
keybind = super+shift+c=copy_to_clipboard
keybind = super+shift+v=paste_from_clipboard
keybind = super+x=text:\\x18
keybind = super+z=text:\\x1a
keybind = super+shift+z=text:\\x19
keybind = ctrl+shift+z=csi:122;6u
keybind = super+backspace=text:\\x15
keybind = super+shift+backspace=text:\\x15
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
keybind = super+f=text:\\x06
keybind = super+r=text:\\x08
keybind = super+shift+f=text:\\x08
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
keybind = ctrl+quote=text:\\u{0301}
GHOSTTY
    else
      cat <<'GHOSTTY'
keybind = super+a=csi:97;6u
keybind = ctrl+shift+a=csi:97;6u
keybind = super+c=text:\\x03
keybind = super+v=text:\\x16
keybind = super+shift+c=copy_to_clipboard
keybind = super+shift+v=paste_from_clipboard
keybind = super+x=text:\\x18
keybind = super+z=text:\\x1a
keybind = super+shift+z=text:\\x19
keybind = ctrl+shift+z=csi:122;6u
keybind = super+backspace=text:\\x15
keybind = super+shift+backspace=text:\\x15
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
keybind = super+f=text:\\x06
keybind = super+r=text:\\x08
keybind = super+shift+f=text:\\x08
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
keybind = ctrl+quote=text:\\u{0301}
GHOSTTY
    fi
    printf '%s\\n' "$MANAGED_END"
  } >> "$GHOSTTY_CONFIG"
  info "Updated SlovoKlad Ghostty settings and keybindings in config.ghostty."
fi

if [[ "$INSTALL_MODE" == source && "$OS" == macos ]]; then
  FRIBIDI_LIB_DIR="$(pkg-config --variable=libdir fribidi 2>/dev/null || true)"
  [[ -n "$FRIBIDI_LIB_DIR" ]] || FRIBIDI_LIB_DIR="$(brew --prefix fribidi)/lib"
  printf '%s\n' "$FRIBIDI_LIB_DIR" > "$INSTALL_DIR/.slovoklad-fribidi-lib-dir"
fi

# Clear any remembered library once after this installation is first launched.
printf '%s\n' "installed" > "$INSTALL_DIR/.slovoklad-first-launch"

mkdir -p "$BIN_DIR"
cat > "$BIN_DIR/slovoklad" <<LAUNCHER
#!/usr/bin/env bash
if [[ "$INSTALL_MODE" == standalone ]]; then
  cd "$DATA_DIR"
  exec "$INSTALL_DIR/slovoklad" "\$@"
fi
cd "$INSTALL_DIR"
export BUNDLE_GEMFILE="$INSTALL_DIR/Gemfile"
export MISE_RUBY_VERSION=4.0.10
if [[ -f "$INSTALL_DIR/.slovoklad-fribidi-lib-dir" ]]; then
  FRIBIDI_LIB_DIR="\$(cat "$INSTALL_DIR/.slovoklad-fribidi-lib-dir")"
  export DYLD_FALLBACK_LIBRARY_PATH="\$FRIBIDI_LIB_DIR"
fi
exec "$MISE_BIN" exec -- bundle exec ruby -C "$DATA_DIR" "$INSTALL_DIR/app.rb" "\$@"
LAUNCHER
chmod +x "$BIN_DIR/slovoklad"

info "Installed application: $INSTALL_DIR"
info "Installation type: $INSTALL_MODE"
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

# Interactive Bash shells read .bashrc, including terminals that do not load .profile.
BASHRC="$HOME/.bashrc"
touch "$BASHRC"
if ! grep -Fq "export PATH=\"$BIN_DIR:" "$BASHRC"; then
  printf '\n# SlovoKlad launcher\nexport PATH="%s:$PATH"\n' "$BIN_DIR" >> "$BASHRC"
fi

# Fish does not read Bash/Zsh profile files. Install a dedicated Fish snippet
# when Fish is the user's shell or is already configured on this machine.
if [[ "${SHELL##*/}" == fish ]] || command -v fish >/dev/null 2>&1 || [[ -d "${XDG_CONFIG_HOME:-$HOME/.config}/fish" ]]; then
  FISH_CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d"
  FISH_PATH_FILE="$FISH_CONF_DIR/slovoklad-path.fish"
  mkdir -p "$FISH_CONF_DIR"
  fish_quote() {
    local value="$1"
    value="${value//\\/\\\\}"
    value="${value//\\'/\\\\'}"
    printf "'%s'" "$value"
  }
  FISH_BIN_DIR="$(fish_quote "$BIN_DIR")"
  if [[ ! -e "$FISH_PATH_FILE" ]]; then
    cat > "$FISH_PATH_FILE" <<FISH_PATH
# SlovoKlad managed PATH
if not contains -- $FISH_BIN_DIR \$PATH
    set -gx PATH $FISH_BIN_DIR \$PATH
end
FISH_PATH
    printf '%s\n' "$FISH_PATH_FILE" > "$INSTALL_DIR/.slovoklad-fish-path-file"
    info "Added $BIN_DIR to Fish PATH configuration."
  elif grep -Fq '# SlovoKlad managed PATH' "$FISH_PATH_FILE" && grep -Fq "$BIN_DIR" "$FISH_PATH_FILE"; then
    printf '%s\n' "$FISH_PATH_FILE" > "$INSTALL_DIR/.slovoklad-fish-path-file"
  else
    warn "Could not configure Fish PATH because $FISH_PATH_FILE already exists; it was left unchanged."
  fi
fi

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
Icon=$INSTALL_DIR/assets/logo.png
DESKTOP
  else
    fail "Ghostty is required to create the SlovoKlad launcher on Linux. Install Ghostty from https://ghostty.org/ and rerun the installer."
  fi
  chmod 644 "$APP_DIR/slovoklad.desktop"
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$APP_DIR" >/dev/null 2>&1 || true
  fi
  info "Desktop launcher: $APP_DIR/slovoklad.desktop"
else
  APP_STAGE="$INSTALL_DIR/.SlovoKlad.app"
  APP_BUNDLE="/Applications/SlovoKlad.app"
  rm -rf "$APP_STAGE"
  mkdir -p "$APP_STAGE/Contents/MacOS" "$APP_STAGE/Contents/Resources"
  cat > "$APP_STAGE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>SlovoKlad</string>
<key>CFBundleIdentifier</key><string>org.slovoklad.launcher</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>SlovoKlad</string>
<key>CFBundleIconFile</key><string>SlovoKlad.icns</string>
</dict></plist>
PLIST
  cat > "$APP_STAGE/Contents/MacOS/SlovoKlad" <<LAUNCHER
#!/bin/bash
case "$TERMINAL_CHOICE" in
  ghostty)
    open -a "${GHOSTTY_APP:-/Applications/Ghostty.app}" --args --working-directory="$DATA_DIR" -e "$BIN_DIR/slovoklad"
    ;;
  iterm)
    osascript - "$DATA_DIR" "$BIN_DIR/slovoklad" <<'APPLESCRIPT'
on run argv
  set shellCommand to "cd " & quoted form of (item 1 of argv) & " && exec " & quoted form of (item 2 of argv)
  tell application "iTerm2"
    set newWindow to (create window with profile "SlovoKlad")
    tell current session of newWindow
      write text shellCommand
    end tell
    activate
  end tell
end run
APPLESCRIPT
    ;;
  *)
    echo "No supported terminal was selected." >&2
    exit 1
    ;;
esac
LAUNCHER
  chmod +x "$APP_STAGE/Contents/MacOS/SlovoKlad"
  ICONSET="$INSTALL_DIR/.SlovoKlad.iconset"
  mkdir -p "$ICONSET"
  for SIZE in 16 32 128 256 512; do
    sips -s format png -z "$SIZE" "$SIZE" "$INSTALL_DIR/assets/logo.png" --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
    DOUBLE=$((SIZE * 2))
    sips -s format png -z "$DOUBLE" "$DOUBLE" "$INSTALL_DIR/assets/logo.png" --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP_STAGE/Contents/Resources/SlovoKlad.icns"
  rm -rf "$ICONSET"
  info "macOS will ask for your password to install SlovoKlad.app in /Applications."
  /usr/bin/sudo -v
  /usr/bin/sudo mkdir -p /Applications
  /usr/bin/sudo rm -rf "$APP_BUNDLE"
  /usr/bin/sudo ditto "$APP_STAGE" "$APP_BUNDLE"
  /usr/bin/sudo /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE" >/dev/null 2>&1 || true
  rm -rf "$APP_STAGE"
  info "macOS app launcher: $APP_BUNDLE (terminal: $TERMINAL_CHOICE)"
  if [[ "$TERMINAL_CHOICE" == iterm ]]; then
    if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-}" != dumb ]]; then
      cyan=$'\033[36m'
      yellow=$'\033[33m'
      reset=$'\033[0m'
    else
      cyan=''
      yellow=''
      reset=''
    fi
    printf '%sThe SlovoKlad profile is installed and will be used by the SlovoKlad.app launcher.%s\n' "$cyan" "$reset"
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

  ITERM_AUTOLAUNCH_DIR="$HOME/Library/Application Support/iTerm2/Scripts/AutoLaunch"
  ITERM_FONT_HELPER="$ITERM_AUTOLAUNCH_DIR/slovoklad_font.py"
  ITERM_BACKUP_DIR="$HOME/Library/Application Support/iTerm2/SlovoKladProfileBackups"
  mkdir -p "$ITERM_AUTOLAUNCH_DIR" "$ITERM_BACKUP_DIR"
  rm -f "$INSTALL_DIR/.slovoklad-iterm-font-helper-backup-path"
  if [[ -e "$ITERM_FONT_HELPER" ]]; then
    cp -p "$ITERM_FONT_HELPER" "$ITERM_BACKUP_DIR/slovoklad_font.py.pre-install-$BACKUP_SUFFIX"
    printf '%s\n' "$ITERM_BACKUP_DIR/slovoklad_font.py.pre-install-$BACKUP_SUFFIX" > "$INSTALL_DIR/.slovoklad-iterm-font-helper-backup-path"
  fi
  [[ -f "$INSTALL_DIR/integrations/iterm2/slovoklad_font.py" ]] || fail "The iTerm2 font helper is missing from $INSTALL_DIR."
  cp "$INSTALL_DIR/integrations/iterm2/slovoklad_font.py" "$ITERM_FONT_HELPER"
  chmod 755 "$ITERM_FONT_HELPER"
  printf '%s\n' "$ITERM_FONT_HELPER" > "$INSTALL_DIR/.slovoklad-iterm-font-helper-path"
  info "Installed the optional iTerm2 font helper."
fi

if [[ "$OS" == linux ]]; then
  info "Example dataset: $DATA_DIR/example.json"
  info "The slovoklad command has been added to your PATH."
  info "To use it now, open a new terminal window, or run: source ~/.bashrc"
  info "Then launch SlovoKlad from Ghostty with: slovoklad"
fi

warn "See INSTALL.md for remaining font prerequisites and terminal-specific instructions."
if [[ "$TERMINAL_CHOICE" == iterm ]]; then
  info "The SlovoKlad.app launcher opens a window using the SlovoKlad profile automatically."
  info "For F3 to switch the ASCII font to Victor Mono in iTerm2, install its Python runtime:"
  info "  iTerm2 > Scripts > Manage > Install Python Runtime, then restart iTerm2."
  info "For sessions opened directly in iTerm2, set SlovoKlad as the default profile:"
  info "  1. Open iTerm2 > Settings > Profiles."
  info "  2. Select SlovoKlad, then choose Other Actions > Set as Default."
  info "  3. Quit iTerm2 completely and start it again for the change to take effect."
  warn "For mouse support, open iTerm2 > Settings > Pointer > General and enable:"
  info "  - Right click reported to apps, does not open menu"
  info "  - ^-Click reported to apps, does not open menu"
fi

