#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/Ikuyu/SlovoKlad.git"
INSTALL_DIR="\${SLOVOKLAD_INSTALL_DIR:-$HOME/.local/share/slovoklad}"
BIN_DIR="\${SLOVOKLAD_BIN_DIR:-$HOME/.local/bin}"
FONT_TMP="$(mktemp -d)"
BACKUP_SUFFIX="$(date +%Y%m%d-%H%M%S)"
trap 'rm -rf "$FONT_TMP"' EXIT

info() { printf '\n[SlovoKlad] %s\n' "$*"; }
warn() { printf '[SlovoKlad] WARNING: %s\n' "$*" >&2; }
fail() { printf '[SlovoKlad] ERROR: %s\n' "$*" >&2; exit 1; }

case "$(uname -s)" in
  Darwin) OS=macos; FONT_DIR="$HOME/Library/Fonts" ;;
  Linux) OS=linux; FONT_DIR="\${XDG_DATA_HOME:-$HOME/.local/share}/fonts" ;;
  *) fail "Use install.ps1 on Windows." ;;
esac

for cmd in git curl unzip ruby bundle; do
  command -v "$cmd" >/dev/null || fail "$cmd is required; install it and retry."
done
ruby -e 'require "rubygems/version"; exit(Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("3.2") ? 0 : 1)' ||
  fail "Ruby 3.2 or newer is required."

if [[ -e "$INSTALL_DIR" ]]; then
  fail "Target already exists: $INSTALL_DIR. The installer will not overwrite or update an existing folder. Set SLOVOKLAD_INSTALL_DIR to choose another location."
fi

mkdir -p "$(dirname "$INSTALL_DIR")" "$BIN_DIR" "$FONT_DIR"
info "Cloning SlovoKlad into $INSTALL_DIR"
git clone --depth 1 "$REPO_URL" "$INSTALL_DIR"

info "Installing Ruby dependencies"
(cd "$INSTALL_DIR" && bundle install)

install_official_font() {
  local url="$1" expected="$2" archive="$3" extract="$FONT_TMP/$3"
  mkdir -p "$extract"
  curl --fail --location --silent --show-error "$url" -o "$FONT_TMP/$archive"
  unzip -q "$FONT_TMP/$archive" -d "$extract"
  local font
  font="$(find "$extract" -type f -iname "$expected" -print -quit)"
  [[ -n "$font" ]] || fail "Could not find $expected in $archive."
  cp "$font" "$FONT_DIR/"
}
info "Installing JetBrains Mono Regular"
JETBRAINS_URL="$(curl --fail --location --silent --show-error https://api.github.com/repos/JetBrains/JetBrainsMono/releases/latest | ruby -rjson -e 'release=JSON.parse(STDIN.read); asset=release.fetch("assets").find { |item| item.fetch("name").end_with?(".zip") }; abort "No JetBrains Mono ZIP asset found" unless asset; puts asset.fetch("browser_download_url")')"
install_official_font "$JETBRAINS_URL" "JetBrainsMono-Regular.ttf" "jetbrains-mono.zip"
info "Installing Victor Mono Regular"
install_official_font "https://raw.githubusercontent.com/rubjo/victor-mono/a5d059ff7a098a4c63ca74ab4c9ff8b9876534bf/public/VictorMonoAll.zip" "VictorMono-Regular.ttf" "victor-mono.zip"

install_bloxwap() {
  local archive="$1" expected="$2" extract="$FONT_TMP/\${archive%.zip}"
  mkdir -p "$extract"
  curl --fail --location --silent --show-error \
    "https://github.com/bloxwap/font/releases/download/v0.4.0/$archive" \
    -o "$FONT_TMP/$archive"
  unzip -q "$FONT_TMP/$archive" -d "$extract"
  local font
  font="$(find "$extract" -type f -iname "$expected" -print -quit)"
  [[ -n "$font" ]] || fail "Could not find $expected in $archive."
  cp "$font" "$FONT_DIR/"
}
info "Installing Bloxwap Mono Hebrew and Arabic"
install_bloxwap BloxwapMonoHebrew.zip BloxwapMonoHebrew-Regular.ttf
install_bloxwap BloxwapMonoArabic.zip BloxwapMonoArabic-Regular.ttf

if [[ "$OS" == linux ]] && command -v fc-cache >/dev/null; then
  fc-cache -f "$FONT_DIR"
fi

# Preserve the user's Ghostty config and manage only a clearly marked block.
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
  ITERM_PREFS="$HOME/Library/Preferences/com.googlecode.iterm2.plist"
  PLIST_BUDDY="/usr/libexec/PlistBuddy"
  if [[ -f "$ITERM_PREFS" && -x "$PLIST_BUDDY" ]]; then
    if pgrep -x iTerm2 >/dev/null 2>&1; then
      warn "iTerm2 is running, so its preferences were not edited. Quit iTerm2 and rerun the installer to enable alternate-screen scrollback automatically."
    else
      cp -p "$ITERM_PREFS" "$ITERM_PREFS.slovoklad-backup-$BACKUP_SUFFIX"
      profile_index=0
      profile_count=0
      while "$PLIST_BUDDY" -c "Print ':New Bookmarks:$profile_index'" "$ITERM_PREFS" >/dev/null 2>&1; do
        profile_path=":New Bookmarks:$profile_index:Scrollback in Alternate Screen"
        if "$PLIST_BUDDY" -c "Set '$profile_path' true" "$ITERM_PREFS" >/dev/null 2>&1; then
          :
        else
          "$PLIST_BUDDY" -c "Add '$profile_path' bool true" "$ITERM_PREFS" >/dev/null
        fi
        profile_count=$((profile_count + 1))
        profile_index=$((profile_index + 1))
      done
      if (( profile_count > 0 )); then
        info "Enabled alternate-screen scrollback in all $profile_count iTerm2 profiles."
      else
        warn "No iTerm2 profiles were found; enable alternate-screen scrollback manually."
      fi
    fi
  else
    info "iTerm2 preferences were not found; its profile settings will be shown as manual steps if you use iTerm2."
  fi
  cat <<'ITERM'
Complete these settings in the iTerm2 profile used for SlovoKlad:
  1. Profiles → Terminal → enable "Save lines to scrollback in alternate screen mode".
  2. Profiles → Keys → set Left Option Key to Esc+.
  3. Profiles → Pointer → enable both "Right click reported to apps, does not open menu"
     and "^-click reported to apps, does not open menu".
  4. Import SlovoKlad.itermkeymap through Profiles → Keys → Key Mappings → Presets → Import.
  5. Set JetBrains Mono Regular as Regular and Victor Mono Regular as Non-ASCII;
     configure the Unicode font exceptions described in INSTALL.md.
iTerm2's profile-specific settings are left to you; the installer does not overwrite
existing key mappings or profile preferences.
ITERM
fi

info "Installed source: $INSTALL_DIR"
info "Launcher: $BIN_DIR/slovoklad"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) warn "$BIN_DIR is not on PATH. Add: export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac
warn "See INSTALL.md for remaining font prerequisites and terminal-specific instructions."
info "Restart your terminal before testing."
