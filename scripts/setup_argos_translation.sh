#!/bin/sh
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
VENV="$ROOT_DIR/.venv"
REQUESTED_PYTHON="${ARGOS_PYTHON:-${PYTHON:-}}"

supports_argos() {
  command -v "$1" >/dev/null 2>&1 || [ -x "$1" ] || return 1
  "$1" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 10) else 1)' >/dev/null 2>&1
}

# Reuse a suitable existing environment. In particular, do not silently
# replace a working Python 3.11 environment with the system Python.
if [ -x "$VENV/bin/python" ] && supports_argos "$VENV/bin/python"; then
  PYTHON="$VENV/bin/python"
else
  PYTHON=""

  # Honour an explicit interpreter choice first.
  if [ -n "${ARGOS_PYTHON:-}" ]; then
    if ! supports_argos "$ARGOS_PYTHON"; then
      printf 'ARGOS_PYTHON must point to Python 3.10 or newer: %s\n' "$ARGOS_PYTHON" >&2
      exit 1
    fi
    PYTHON="$ARGOS_PYTHON"
  elif [ -n "${PYTHON:-}" ]; then
    if ! supports_argos "$PYTHON"; then
      printf 'PYTHON must point to Python 3.10 or newer: %s\n' "$PYTHON" >&2
      exit 1
    fi
  else
    # Homebrew's versioned Python keeps its unversioned executable here.
    for candidate in \
      python3.11 \
      /opt/homebrew/opt/python@3.11/libexec/bin/python3 \
      /usr/local/opt/python@3.11/libexec/bin/python3 \
      python3 \
      python
    do
      if supports_argos "$candidate"; then
        PYTHON="$candidate"
        break
      fi
    done
  fi

  if [ -z "$PYTHON" ]; then
    printf 'Python 3.10 or newer is required. Install Python 3.11 or set ARGOS_PYTHON.\n' >&2
    exit 1
  fi

  # A previous setup may have created this environment with Python 3.9.
  # Recreate only that incompatible virtual environment.
  if [ -e "$VENV" ]; then
    printf 'Replacing the existing .venv because it uses an unsupported Python version.\n'
    rm -rf "$VENV"
  fi
  "$PYTHON" -m venv "$VENV"
  PYTHON="$VENV/bin/python"
fi

printf 'Using Python: '
"$PYTHON" --version
"$PYTHON" -m pip install --upgrade pip
"$PYTHON" -m pip install "argostranslate>=1.11,<2"
"$PYTHON" "$ROOT_DIR/scripts/argos_translate.py" --prepare
"$PYTHON" "$ROOT_DIR/scripts/argos_translate.py" --smoke-test

printf '\nArgos Translate is ready for SlovoKlad.\n'
