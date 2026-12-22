#!/usr/bin/env bash
set -euo pipefail

# Isolate Tebako's launcher/runtime from SlovoKlad, its gems, and native libraries.
# Example: TEBAKO_RUBY_VERSION=3.4.2 TEBAKO_MODE=shared-runtime TEBAKO_NO_INSTALL=0 bash scripts/tebako-minimal-repro.sh
RUBY_VERSION="${TEBAKO_RUBY_VERSION:-4.0.10}"
MODE="${TEBAKO_MODE:-self-contained}"
NO_INSTALL="${TEBAKO_NO_INSTALL:-1}"
EXPECTED_VERSION="${TEBAKO_EXPECTED_VERSION:-2.8.107}"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tebako-minimal-XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

# Match build.rb: the official standalone CLI in ~/.local/bin must win over
# any older RubyGems-installed executable. TEBAKO_BIN can pin an exact binary.
export PATH="$HOME/.local/bin:$PATH"
if [[ -n "${TEBAKO_BIN:-}" ]]; then
  TEBAKO_CMD="$TEBAKO_BIN"
else
  TEBAKO_CMD="$(command -v tebako || true)"
fi

if [[ -z "$TEBAKO_CMD" || ! -x "$TEBAKO_CMD" ]]; then
  echo "ERROR: no executable Tebako CLI found. Checked PATH and ~/.local/bin." >&2
  exit 2
fi

echo "Tebako executable: $TEBAKO_CMD"
CLI_VERSION="$("$TEBAKO_CMD" --version 2>&1)"
echo "$CLI_VERSION"
if [[ "$CLI_VERSION" != *"version $EXPECTED_VERSION"* ]]; then
  echo "ERROR: expected Tebako CLI $EXPECTED_VERSION, but selected: $CLI_VERSION" >&2
  echo "Set TEBAKO_BIN to the correct executable or install the expected CLI first." >&2
  exit 2
fi

mkdir -p "$WORK_DIR/source"
cat > "$WORK_DIR/source/main.rb" <<'RUBY'
puts "TEBAKO_MINIMAL_OK"
STDOUT.flush
RUBY

echo "Building minimal package: Ruby $RUBY_VERSION, mode $MODE..."

if [[ "$NO_INSTALL" == "1" ]]; then
  "$TEBAKO_CMD" press \
    -r "$WORK_DIR/source" \
    -e main.rb \
    -o "$WORK_DIR/minimal-app" \
    -R "$RUBY_VERSION" \
    -m "$MODE" \
    --no-install
else
  "$TEBAKO_CMD" press \
    -r "$WORK_DIR/source" \
    -e main.rb \
    -o "$WORK_DIR/minimal-app" \
    -R "$RUBY_VERSION" \
    -m "$MODE"
fi

test -x "$WORK_DIR/minimal-app" || {
  echo "ERROR: Tebako did not create an executable package." >&2
  exit 1
}

echo "Running minimal package (15-second limit)..."
python3 - "$WORK_DIR/minimal-app" <<'PY'
import os
import signal
import subprocess
import sys

executable = sys.argv[1]
process = subprocess.Popen(
    [executable],
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    text=True,
    start_new_session=True,
)
try:
    output, _ = process.communicate(timeout=15)
except subprocess.TimeoutExpired:
    os.killpg(process.pid, signal.SIGKILL)
    output, _ = process.communicate()
    print(output[-12000:])
    raise SystemExit(
        "FAIL: minimal Tebako package did not exit within 15 seconds; "
        "this reproduces a runtime/launcher problem without SlovoKlad."
    )

print(output[-12000:])
if process.returncode != 0:
    raise SystemExit(f"FAIL: minimal package exited with status {process.returncode}.")
if "TEBAKO_MINIMAL_OK" not in output:
    raise SystemExit("FAIL: minimal package did not execute its Ruby entrypoint.")

print("PASS: minimal Tebako package executed its Ruby entrypoint and exited normally.")
PY
