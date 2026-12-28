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

