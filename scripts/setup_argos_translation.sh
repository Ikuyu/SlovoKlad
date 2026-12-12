#!/bin/sh
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
PYTHON="${PYTHON:-python3}"
VENV="$ROOT_DIR/.venv"

"$PYTHON" -m venv "$VENV"
"$VENV/bin/python" -m pip install --upgrade pip
"$VENV/bin/python" -m pip install "argostranslate>=1.11,<2"
"$VENV/bin/python" "$ROOT_DIR/scripts/argos_translate.py" --prepare
"$VENV/bin/python" "$ROOT_DIR/scripts/argos_translate.py" --smoke-test

printf '\nArgos Translate is ready for SlovoKlad.\n'
