#!/usr/bin/env python3
"""Regression test: pressing Enter must re-prompt for the install mode."""

import os
import pty
import re
import select
import subprocess
import tempfile
import time
from pathlib import Path

root = Path(__file__).resolve().parents[1]
installer = (root / "install.sh").read_text()
match = re.search(r"(?ms)^read_key_choice\(\) \{.*?^\}", installer)
if not match:
    raise SystemExit("Could not find read_key_choice() in install.sh")

with tempfile.TemporaryDirectory() as directory:
    function_file = Path(directory) / "read_key_choice.sh"
    function_file.write_text(match.group(0) + "\n")
    master, slave = pty.openpty()
    process = subprocess.Popen(
        [
            "bash",
            "-c",
            'source "$1"; read_key_choice "Select an option" \'[1/2]\' \'\'; choice="$REPLY"; '
            'printf "\\nRESULT=%s\\n" "$choice"',
            "installer-choice-test",
            str(function_file),
        ],
        stdin=slave,
        stdout=slave,
        stderr=slave,
        close_fds=True,
    )
    os.close(slave)
    output = ""
    prompts_sent = 0
    deadline = time.monotonic() + 5
    try:
        while time.monotonic() < deadline and process.poll() is None:
            readable, _, _ = select.select([master], [], [], 0.1)
            if not readable:
                continue
            try:
                chunk = os.read(master, 4096).decode(errors="replace")
            except OSError:
                break
            output += chunk
            while prompts_sent < 3 and output.count("Select an option") > prompts_sent:
                os.write(master, b"\n" if prompts_sent < 2 else b"2")
                prompts_sent += 1
        return_code = process.wait(timeout=1)
    finally:
        os.close(master)
        if process.poll() is None:
            process.kill()
            process.wait()

expected_reprompt = "Select an option [1/2] \\r\\x1b[KSelect an option [1/2] "
if (
    return_code != 0
    or prompts_sent != 3
    or "RESULT=2" not in output
    or expected_reprompt not in output
    or "Please press one of the displayed keys." in output
):
    raise SystemExit(
        "Empty-choice regression test failed. "
        f"exit={return_code}, prompts_answered={prompts_sent}, output={output!r}"
    )

print("PASS: two empty Enter presses re-prompt; explicit choice 2 is accepted.")
