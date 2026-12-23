#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/Ikuyu/SlovoKlad.git"
INSTALL_DIR="${SLOVOKLAD_INSTALL_DIR:-$HOME/.local/share/slovoklad}"
BIN_DIR="${SLOVOKLAD_BIN_DIR:-$HOME/.local/bin}"
FONT_TMP="$(mktemp -d)"
BACKUP_SUFFIX="$(date +%Y%m%d-%H%M%S)"
cleanup() { rm -rf "$FONT_TMP"; }
trap cleanup EXIT

info() { printf '\n[SlovoKlad] %s\n' "$*"; }
warn() { printf '[SlovoKlad] WARNING: %s\n' "$*" >&2; }
fail() { printf '[SlovoKlad] ERROR: %s\n' "$*" >&2; exit 1; }

case "$(uname -s)" in
  Darwin) OS=macos; FONT_DIR="$HOME/Library/Fonts" ;;
  Linux) OS=linux; FONT_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/fonts" ;;
  *) fail "This installer supports macOS and Linux. Use install.ps1 on Windows." ;;
esac

command -v git >/dev/null || fail "Git is required. Install Git, then run this installer again."
command -v curl >/dev/null || fail "curl is required."
command -v unzip >/dev/null || fail "unzip is required."
command -v ruby >/dev/null || fail "Ruby 3.2+ is required. Install Ruby (Mise is recommended), then retry."
ruby -e 'exit(Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("3.2") ? 0 : 1)' || fail "Ruby 3.2 or newer is required."
command -v bundle >/dev/null || fail "Bundler is required. Run: gem install bundler"

if [[ -e "$INSTALL_DIR" ]]; then
  if [[ -d "$INSTALL_DIR/.git" ]]; then
    fail "An installation already exists at $INSTALL_DIR. This installer will not overwrite or update it. Move it aside or choose SLOVOKLAD_INSTALL_DIR."
  fi
  fail "The target path exists and is not a SlovoKlad Git checkout: $INSTALL_DIR"
fi

mkdir -p "$(dirname "$INSTALL_DIR")" "$BIN_DIR" "$FONT_DIR"
info "Cloning SlovoKlad into $INSTALL_DIR"
git clone --depth 1 "$REPO_URL" "$INSTALL_DIR"

info "Installing Ruby dependencies"
(
  cd "$INSTALL_DIR"
  bundle install
)

if [[ "$OS" == macos ]]; then
  if command -v brew >/dev/null; then
    info "Installing JetBrains Mono with Homebrew"
    brew install --cask font-jetbrains-mono
  else
    warn "Homebrew was not found; JetBrains Mono must be installed manually."
  fi
fi

install_bloxwap() {
  local archive="$1" family="$2" expected="$3"
  local url="https://github.com/bloxwap/font/releases/download/v0.4.0/$archive"
  local extract="$FONT_TMP/$family"
  mkdir -p "$extract"
  curl --fail --location --silent --show-error "$url" -o "$FONT_TMP/$archive"
  unzip -q "$FONT_TMP/$archive" -d "$extract"
  local font
  font="$(find "$extract" -type f -iname "$expected" -print -quit)"
  [[ -n "$font" ]] || fail "Could not find $expected in the official $archive archive."
  cp "$font" "$FONT_DIR/"
}
info "Installing Bloxwap Mono Hebrew and Arabic fonts"
install_bloxwap "BloxwapMonoHebrew.zip" "hebrew" "BloxwapMonoHebrew-Regular.ttf"
install_bloxwap "BloxwapMonoArabic.zip" "arabic" "BloxwapMonoArabic-Regular.ttf"

if [[ "$OS" == linux ]]; then
  command -v fc-cache >/dev/null && fc-cache -f "$FONT_DIR" || warn "fc-cache not found; restart the terminal or refresh the font cache manually."
fi

# Add only a managed block; preserve every user-owned line.
if command -v ghostty >/dev/null || [[ -d "$HOME/.config/ghostty" ]]; then
  GHOSTTY_DIR="$HOME/.config/ghostty"
  GHOSTTY_CONFIG="$GHOSTTY_DIR/config"
  mkdir -p "$GHOSTTY_DIR"
  if [[ -f "$GHOSTTY_CONFIG" ]]; then
    cp -p "$GHOSTTY_CONFIG" "$GHOSTTY_CONFIG.slovoklad-backup-$BACKUP_SUFFIX"
  else
    : > "$GHOSTTY_CONFIG"
  fi
  if ! grep -q '^# >>> SLOVOKLAD MANAGED SETTINGS >>>$' "$GHOSTTY_CONFIG"; then
    cat >> "$GHOSTTY_CONFIG" <<'GHOSTTY'


# >>> SLOVOKLAD MANAGED SETTINGS >>>
mouse-shift-capture = true
font-family = "JetBrains Mono"
font-family = "Victor Mono"
font-family = "Bloxwap Mono Hebrew"
font-family = "Bloxwap Mono Arabic"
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
    if [[ "$OS" == macos ]] && ! grep -q '^macos-option-as-alt = left
  else
    warn "A SlovoKlad-managed Ghostty block already exists; left it unchanged."
  fi
fi

mkdir -p "$BIN_DIR"
cat > "$BIN_DIR/slovoklad" <<LAUNCHER
#!/usr/bin/env bash
cd "$INSTALL_DIR"
exec bundle exec ruby app.rb "\$@"
LAUNCHER
chmod +x "$BIN_DIR/slovoklad"

if [[ "$OS" == macos ]]; then
  cat <<'ITERM'
iTerm2 was detected only if its preferences/application are present. Complete these profile-specific steps in iTerm2:
  1. Profiles → Terminal → enable "Save lines to scrollback in alternate screen mode".
  2. Profiles → Keys → set Left Option Key to Esc+.
  3. Profiles → Pointer → enable both "Right click reported to apps, does not open menu"
     and "^-click reported to apps, does not open menu".
  4. Import SlovoKlad.itermkeymap via Profiles → Keys → Key Mappings → Presets → Import.
  5. Set JetBrains Mono as Regular and Victor Mono as Non-ASCII; add the Unicode exceptions
     described in INSTALL.md for box drawing, Hebrew, and all three Arabic ranges.
These are deliberately guided rather than edited in the iTerm2 plist: profile UUIDs and
user key mappings vary, and blindly replacing them could destroy custom settings.
ITERM
fi

cat <<EOF

Installation files: $INSTALL_DIR
Launcher: $BIN_DIR/slovoklad
EOF

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) warn "$BIN_DIR is not on PATH. Add this to your shell profile: export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac

warn "Check INSTALL.md for platform dependencies, Ghostty keybindings, and the remaining terminal-specific steps."
info "Installation completed. Restart your terminal before testing fonts."
 "$GHOSTTY_CONFIG"; then
      printf '\\nmacos-option-as-alt = left\\n' >> "$GHOSTTY_CONFIG"
    fi
    info "Added SlovoKlad Ghostty settings and keybindings."
  else
    warn "A SlovoKlad-managed Ghostty block already exists; left it unchanged."
  fi
fi

mkdir -p "$BIN_DIR"
cat > "$BIN_DIR/slovoklad" <<LAUNCHER
#!/usr/bin/env bash
cd "$INSTALL_DIR"
exec bundle exec ruby app.rb "\$@"
LAUNCHER
chmod +x "$BIN_DIR/slovoklad"

if [[ "$OS" == macos ]]; then
  cat <<'ITERM'
iTerm2 was detected only if its preferences/application are present. Complete these profile-specific steps in iTerm2:
  1. Profiles → Terminal → enable "Save lines to scrollback in alternate screen mode".
  2. Profiles → Keys → set Left Option Key to Esc+.
  3. Profiles → Pointer → enable both "Right click reported to apps, does not open menu"
     and "^-click reported to apps, does not open menu".
  4. Import SlovoKlad.itermkeymap via Profiles → Keys → Key Mappings → Presets → Import.
  5. Set JetBrains Mono as Regular and Victor Mono as Non-ASCII; add the Unicode exceptions
     described in INSTALL.md for box drawing, Hebrew, and all three Arabic ranges.
These are deliberately guided rather than edited in the iTerm2 plist: profile UUIDs and
user key mappings vary, and blindly replacing them could destroy custom settings.
ITERM
fi

cat <<EOF

Installation files: $INSTALL_DIR
Launcher: $BIN_DIR/slovoklad
EOF

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) warn "$BIN_DIR is not on PATH. Add this to your shell profile: export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac

warn "Check INSTALL.md for platform dependencies, Ghostty keybindings, and the remaining terminal-specific steps."
info "Installation completed. Restart your terminal before testing fonts."
