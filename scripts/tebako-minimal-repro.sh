#!/usr/bin/env bash
set -euo pipefail

# Isolate Tebako's launcher/runtime from SlovoKlad, its gems, and native libraries.
# Example: TEBAKO_RUBY_VERSION=3.4.2 TEBAKO_MODE=shared-runtime TEBAKO_NO_INSTALL=0 bash scripts/tebako-minimal-repro.sh
RUBY_VERSION="${TEBAKO_RUBY_VERSION:-4.0.10}"
MODE="${TEBAKO_MODE:-self-contained}"
NO_INSTALL="${TEBAKO_NO_INSTALL:-1}"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tebako-minimal-XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

# Match build.rb: the official standalone CLI in ~/.local/bin must win over
# any older RubyGems-installed executable.
export PATH="$HOME/.local/bin:$PATH"

mkdir -p "$WORK_DIR/source"
cat > "$WORK_DIR/source/main.rb" <<'RUBY'
puts "TEBAKO_MINIMAL_OK"
STDOUT.flush
RUBY

echo "Tebako CLI:"
tebako --version
echo "Building minimal package: Ruby $RUBY_VERSION, mode $MODE..."

PRESS_ARGS=()
if [[ "$NO_INSTALL" == "1" ]]; then
  PRESS_ARGS+=(--no-install)
fi

tebako press \
  -r "$WORK_DIR/source" \
  -e main.rb \
  -o "$WORK_DIR/minimal-app" \
  -R "$RUBY_VERSION" \
  -m "$MODE" \
  "${PRESS_ARGS[@]}"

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
