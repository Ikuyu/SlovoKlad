#!/usr/bin/env bash
set -Eeuo pipefail

INSTALL_DIR="${SLOVOKLAD_INSTALL_DIR:-$HOME/.local/share/slovoklad}"
BIN_DIR="${SLOVOKLAD_BIN_DIR:-$HOME/.local/bin}"
DATA_DIR="${SLOVOKLAD_DATA_DIR:-$HOME/Documents/SlovoKlad}"
STAMP="$(date +%Y%m%d-%H%M%S)"

read_key_choice() {
  local prompt="$1" choices="$2" default="$3" answer allowed
  if [[ -t 0 ]]; then
    while true; do
      printf '%s %s: ' "$prompt" "$choices" >&2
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

info() { printf '%s\n' "$*"; }
warn() {
  if [[ -t 2 && -z "${NO_COLOR:-}" && "${TERM:-}" != dumb ]]; then
    printf '\033[33mWARNING:\033[39m %s\n' "$*" >&2
  else
    printf 'WARNING: %s\n' "$*" >&2
  fi
}
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

if [[ ! -d "$INSTALL_DIR" ]]; then
  warn "SlovoKlad installation not found. It may already have been removed."
  if [[ -z "${SLOVOKLAD_INSTALL_DIR:-}" ]]; then
    info "If SlovoKlad is installed in a custom location, set SLOVOKLAD_INSTALL_DIR and run this script again."
  fi
  exit 0
fi
[[ -f "$INSTALL_DIR/.slovoklad-install-marker" ]] || fail "No SlovoKlad installer marker found in $INSTALL_DIR; refusing to remove this directory."

# Prefer the exact locations recorded by the installer, including custom paths.
if [[ -f "$INSTALL_DIR/.slovoklad-data-dir" ]]; then
  IFS= read -r recorded_data_dir < "$INSTALL_DIR/.slovoklad-data-dir" || true
  [[ -n "${recorded_data_dir:-}" ]] && DATA_DIR="$recorded_data_dir"
fi
if [[ -f "$INSTALL_DIR/.slovoklad-bin-dir" ]]; then
  IFS= read -r recorded_bin_dir < "$INSTALL_DIR/.slovoklad-bin-dir" || true
  [[ -n "${recorded_bin_dir:-}" ]] && BIN_DIR="$recorded_bin_dir"
fi

OS="$(uname -s)"
printf 'This removes SlovoKlad program files, launchers, and fonts installed by its installer.\n'
printf 'Personal data will not be removed (default: %s).\n' "$DATA_DIR"
if [[ "$OS" == Darwin ]]; then
  printf 'Existing Ghostty and iTerm2 profiles will be preserved.\n'
  printf 'The SlovoKlad iTerm2 profile will be backed up before removal.\n'
else
  printf 'Existing Ghostty personal settings will be preserved.\n'
fi
if [[ -n "${SLOVOKLAD_UNINSTALL_CONFIRM:-}" ]]; then
  answer="$(printf '%s' "$SLOVOKLAD_UNINSTALL_CONFIRM" | tr '[:upper:]' '[:lower:]')"
elif [[ -t 0 ]]; then
  answer="$(read_key_choice 'Continue with uninstall?' '[y/N]' 'n')"
else
  answer='n'
fi
case "${answer:-}" in
  y|Y|yes|YES) ;;
  *) info "Cancelled: Uninstall."; exit 0 ;;
esac

if [[ "$OS" == Darwin ]]; then
  FONT_DIR="$HOME/Library/Fonts"
  APP_BUNDLE="/Applications/SlovoKlad.app"
  APP_INFO="$APP_BUNDLE/Contents/Info.plist"
  APP_EXECUTABLE="$APP_BUNDLE/Contents/MacOS/SlovoKlad"
  if [[ -d "$APP_BUNDLE" && ! -L "$APP_BUNDLE" &&
        -f "$APP_INFO" && ! -L "$APP_INFO" &&
        -f "$APP_EXECUTABLE" && ! -L "$APP_EXECUTABLE" ]] &&
     grep -Fq '<string>org.slovoklad.launcher</string>' "$APP_INFO" &&
     grep -Fq '<key>CFBundleExecutable</key><string>SlovoKlad</string>' "$APP_INFO"; then
    if [[ -w /Applications ]]; then rm -rf "$APP_BUNDLE"; else sudo rm -rf "$APP_BUNDLE"; fi
  else
    info "Kept: /Applications/SlovoKlad.app (not recognized as an installer-managed launcher)."
  fi
else
  FONT_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/fonts"
  APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
fi
if [[ -f "$INSTALL_DIR/.slovoklad-font-dir" ]]; then
  IFS= read -r recorded_font_dir < "$INSTALL_DIR/.slovoklad-font-dir" || true
  [[ -n "${recorded_font_dir:-}" ]] && FONT_DIR="$recorded_font_dir"
fi
if [[ "$OS" == Linux ]]; then
  if [[ -f "$INSTALL_DIR/.slovoklad-app-dir" ]]; then
    IFS= read -r recorded_app_dir < "$INSTALL_DIR/.slovoklad-app-dir" || true
    [[ -n "${recorded_app_dir:-}" ]] && APP_DIR="$recorded_app_dir"
  fi
  # The installer refuses to overwrite an existing launcher at this exact
  # path, so a slovoklad.desktop file here is installer-managed even when an
  # older launcher does not contain the current install/bin paths.
  if [[ -f "$APP_DIR/slovoklad.desktop" ]]; then
    rm -f "$APP_DIR/slovoklad.desktop"
    info "Removed: SlovoKlad Linux desktop launcher."
    if command -v update-desktop-database >/dev/null 2>&1; then
      update-desktop-database "$APP_DIR" >/dev/null 2>&1 || true
    fi
  else
    info "No SlovoKlad Linux desktop launcher found in $APP_DIR."
  fi
fi

FONT_MANIFEST="$INSTALL_DIR/.slovoklad-installed-fonts"
REMOVE_FONTS="${SLOVOKLAD_UNINSTALL_REMOVE_FONTS:-}"
if [[ -f "$FONT_MANIFEST" ]]; then
  if [[ -z "$REMOVE_FONTS" && -t 0 ]]; then
    REMOVE_FONTS="$(read_key_choice 'Also remove fonts installed by SlovoKlad?' '[y/N]' 'n')"
  fi
  case "${REMOVE_FONTS:-}" in
    y|Y|yes|YES|1|true|TRUE)
      while IFS= read -r font; do
        [[ -n "$font" ]] || continue
        case "$font" in
          "$FONT_DIR"/*) rm -f -- "$font" ;;
          *) warn "Ignored: Font path outside the user font directory: $font" ;;
        esac
      done < "$FONT_MANIFEST"
      info "Removed: Fonts installed by SlovoKlad."
      ;;
    *)
      info "Kept: Fonts installed by SlovoKlad."
      ;;
  esac
fi
GHOSTTY_CONFIG="$HOME/.config/ghostty/config"
if [[ -f "$GHOSTTY_CONFIG" ]] && grep -q '^# >>> SLOVOKLAD MANAGED SETTINGS >>>$' "$GHOSTTY_CONFIG"; then
  cp -p "$GHOSTTY_CONFIG" "$GHOSTTY_CONFIG.pre-uninstall-$STAMP"
  tmp="$(mktemp)"
  awk '
    /^# >>> SLOVOKLAD MANAGED SETTINGS >>>$/ { skip=1; next }
    /^# <<< SLOVOKLAD MANAGED SETTINGS <<<$/ { skip=0; next }
    !skip { print }
  ' "$GHOSTTY_CONFIG" > "$tmp"
  mv "$tmp" "$GHOSTTY_CONFIG"
  info "Removed: SlovoKlad Ghostty settings (Backup: $GHOSTTY_CONFIG.pre-uninstall-$STAMP)."
fi

for profile in "$HOME/.profile" "$HOME/.zprofile" "$HOME/.bashrc"; do
  [[ -f "$profile" ]] || continue
  tmp="$(mktemp)"
  awk -v entry="export PATH=\"$BIN_DIR:\$PATH\"" '
    $0 == entry { next }
    $0 == "# SlovoKlad launcher" { next }
    { print }
  ' "$profile" > "$tmp"
  if ! cmp -s "$profile" "$tmp"; then
    cp -p "$profile" "$profile.pre-uninstall-$STAMP"
    mv "$tmp" "$profile"
  else
    rm -f "$tmp"
  fi
done

# Remove only the exact Fish snippet created by the installer. Preserve it if
# the user has edited or replaced the file since installation.
if [[ -f "$INSTALL_DIR/.slovoklad-fish-path-file" ]]; then
  IFS= read -r fish_path_file < "$INSTALL_DIR/.slovoklad-fish-path-file" || true
  if [[ -n "${fish_path_file:-}" && -f "$fish_path_file" ]]; then
    fish_quote() {
      local value="$1"
      value="${value//\\/\\\\}"
      value="${value//\\'/\\\\'}"
      printf "'%s'" "$value"
    }
    fish_bin_dir="$(fish_quote "$BIN_DIR")"
    expected_fish_file="$(mktemp)"
    cat > "$expected_fish_file" <<FISH_PATH
# SlovoKlad managed PATH
if not contains -- $fish_bin_dir \$PATH
    set -gx PATH $fish_bin_dir \$PATH
end
FISH_PATH
    if cmp -s "$fish_path_file" "$expected_fish_file"; then
      rm -f "$fish_path_file"
      rmdir "$(dirname "$fish_path_file")" 2>/dev/null || true
      info "Removed: SlovoKlad Fish PATH configuration."
    else
      warn "Kept modified Fish configuration: $fish_path_file"
    fi
    rm -f "$expected_fish_file"
  fi
fi

if [[ "$OS" == Darwin && -f "$INSTALL_DIR/.slovoklad-iterm-font-helper-path" ]]; then
  ITERM_FONT_HELPER="$(cat "$INSTALL_DIR/.slovoklad-iterm-font-helper-path")"
  EXPECTED_ITERM_FONT_HELPER="$HOME/Library/Application Support/iTerm2/Scripts/AutoLaunch/slovoklad_font.py"
  if [[ "$ITERM_FONT_HELPER" == "$EXPECTED_ITERM_FONT_HELPER" && -f "$ITERM_FONT_HELPER" ]]; then
    BACKUP_PATH=""
    if [[ -f "$INSTALL_DIR/.slovoklad-iterm-font-helper-backup-path" ]]; then
      BACKUP_PATH="$(cat "$INSTALL_DIR/.slovoklad-iterm-font-helper-backup-path")"
    fi
    if [[ -n "$BACKUP_PATH" && -f "$BACKUP_PATH" ]]; then
      cp -p "$BACKUP_PATH" "$ITERM_FONT_HELPER"
      info "Restored the previous iTerm2 AutoLaunch script."
    else
      rm -f "$ITERM_FONT_HELPER"
      info "Removed the SlovoKlad iTerm2 font helper."
    fi
  fi
fi

if [[ "$OS" == Darwin && -f "$INSTALL_DIR/.slovoklad-iterm-profile-path" ]]; then
  ITERM_PROFILE_FILE="$(cat "$INSTALL_DIR/.slovoklad-iterm-profile-path")"
  EXPECTED_ITERM_PROFILE="$HOME/Library/Application Support/iTerm2/DynamicProfiles/com.ikuyu.slovoklad.json"
  if [[ "$ITERM_PROFILE_FILE" == "$EXPECTED_ITERM_PROFILE" && -f "$ITERM_PROFILE_FILE" ]]; then
    ITERM_PROFILE_BACKUP_DIR="$HOME/Library/Application Support/iTerm2/SlovoKladProfileBackups"
    mkdir -p "$ITERM_PROFILE_BACKUP_DIR"
    cp -p "$ITERM_PROFILE_FILE" "$ITERM_PROFILE_BACKUP_DIR/com.ikuyu.slovoklad.json.pre-uninstall-$STAMP"
    rm -f "$ITERM_PROFILE_FILE"
    info "Removed: SlovoKlad iTerm2 profile (Backup: $ITERM_PROFILE_BACKUP_DIR)."
  fi
fi

if [[ -f "$BIN_DIR/slovoklad" && ! -L "$BIN_DIR/slovoklad" ]] &&
   grep -Fq "$INSTALL_DIR" "$BIN_DIR/slovoklad"; then
  rm -f "$BIN_DIR/slovoklad"
fi
rmdir "$BIN_DIR" 2>/dev/null || true
rm -rf "$INSTALL_DIR"

if [[ "$OS" == Linux ]] && command -v fc-cache >/dev/null; then
  fc-cache -f "$FONT_DIR" >/dev/null 2>&1 || true
fi

info "Removed: SlovoKlad program files and installer-created launchers."
info "Kept: Personal data at $DATA_DIR"
info "Next step: Open a new terminal session to refresh PATH."
if [[ "$OS" == Linux ]]; then
  info "Or refresh the current Bash session with: source ~/.bashrc"
fi
