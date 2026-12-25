#!/usr/bin/env bash
set -Eeuo pipefail

INSTALL_DIR="${SLOVOKLAD_INSTALL_DIR:-$HOME/.local/share/slovoklad}"
[[ -f "$INSTALL_DIR/.slovoklad-install-marker" ]] || {
  printf 'No installer-managed SlovoKlad installation found at %s\n' "$INSTALL_DIR" >&2
  exit 1
}
DATA_DIR="$(cat "$INSTALL_DIR/.slovoklad-data-dir" 2>/dev/null || true)"
BIN_DIR="$(cat "$INSTALL_DIR/.slovoklad-bin-dir" 2>/dev/null || true)"
FONT_DIR="$(cat "$INSTALL_DIR/.slovoklad-font-dir" 2>/dev/null || true)"
OS="$(uname -s)"
APP_DIR="$(cat "$INSTALL_DIR/.slovoklad-app-dir" 2>/dev/null || true)"

printf 'This will remove the SlovoKlad application installed at:\n  %s\n' "$INSTALL_DIR"
printf 'Personal data will be kept at:\n  %s\n' "${DATA_DIR:-unknown}"
printf 'Installer-managed launchers and configuration will be removed.\n'
printf 'Continue? [y/N] '
IFS= read -r -n 1 answer || true
printf '\n'
answer="$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')"
[[ "$answer" == y ]] || exit 0
printf 'Keep installed fonts? [Y/n] '
IFS= read -r -n 1 keep_fonts || true
printf '\n'
keep_fonts="$(printf '%s' "$keep_fonts" | tr '[:upper:]' '[:lower:]')"
REMOVE_FONTS=0
[[ "$keep_fonts" == n ]] && REMOVE_FONTS=1

if [[ -n "$BIN_DIR" && -f "$BIN_DIR/slovoklad" && ! -L "$BIN_DIR/slovoklad" ]] &&
   grep -Fq "$INSTALL_DIR" "$BIN_DIR/slovoklad"; then
  rm -f "$BIN_DIR/slovoklad"
fi

if [[ "$REMOVE_FONTS" == 1 && -f "$INSTALL_DIR/.slovoklad-installed-fonts" && -n "$FONT_DIR" ]]; then
  while IFS= read -r font; do
    [[ -n "$font" && "$font" == "$FONT_DIR/"* ]] && rm -f -- "$font"
  done < "$INSTALL_DIR/.slovoklad-installed-fonts"
fi

GHOSTTY_CONFIG="$HOME/.config/ghostty/config"
if [[ -f "$GHOSTTY_CONFIG" ]] && grep -q '^# >>> SLOVOKLAD MANAGED SETTINGS >>>$' "$GHOSTTY_CONFIG"; then
  tmp="$(mktemp)"
  awk '
    /^# >>> SLOVOKLAD MANAGED SETTINGS >>>$/ { skip=1; next }
    /^# <<< SLOVOKLAD MANAGED SETTINGS <<<$/{ skip=0; next }
    !skip { print }
  ' "$GHOSTTY_CONFIG" > "$tmp"
  cat "$tmp" > "$GHOSTTY_CONFIG"
  rm -f "$tmp"
fi

if [[ "$OS" == Linux && -n "$APP_DIR" && -f "$APP_DIR/slovoklad.desktop" ]] &&
   grep -Fq "$INSTALL_DIR" "$APP_DIR/slovoklad.desktop"; then
  rm -f "$APP_DIR/slovoklad.desktop"
fi

if [[ "$OS" == Darwin ]]; then
  APP_BUNDLE="/Applications/SlovoKlad.app"
  if [[ -f "$APP_BUNDLE/Contents/Info.plist" ]] &&
     grep -Fq '<string>org.slovoklad.launcher</string>' "$APP_BUNDLE/Contents/Info.plist"; then
    # Try without administrator privileges first; /Applications may be user-writable.
    if ! rm -rf "$APP_BUNDLE" 2>/dev/null; then
      sudo rm -rf "$APP_BUNDLE"
    fi
  fi
  ITERM_PROFILE_PATH="$(cat "$INSTALL_DIR/.slovoklad-iterm-profile-path" 2>/dev/null || true)"
  if [[ -n "$ITERM_PROFILE_PATH" && -f "$ITERM_PROFILE_PATH" ]]; then
    BACKUP_DIR="$HOME/Library/Application Support/iTerm2/SlovoKladProfileBackups"
    latest_backup="$(find "$BACKUP_DIR" -maxdepth 1 -type f -name 'com.ikuyu.slovoklad.json.pre-install-*' -print 2>/dev/null | sort | tail -n 1)"
    if [[ -n "$latest_backup" ]]; then
      cp "$latest_backup" "$ITERM_PROFILE_PATH"
    else
      rm -f "$ITERM_PROFILE_PATH"
    fi
  fi
fi

for profile in "$HOME/.profile" "$HOME/.zprofile" "$HOME/.bashrc"; do
  [[ -f "$profile" ]] || continue
  tmp="$(mktemp)"
  grep -Fv "# SlovoKlad launcher" "$profile" | grep -Fv "export PATH=\"$BIN_DIR:\$PATH\"" > "$tmp" || true
  cat "$tmp" > "$profile"
  rm -f "$tmp"
done

rm -rf "$INSTALL_DIR"
printf 'SlovoKlad application removed. Personal data was preserved.\n'
