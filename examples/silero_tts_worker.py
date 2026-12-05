#!/usr/bin/env python3
"""Persistent Silero v5.6 Russian TTS worker for SlovoKlad.

Protocol: read one JSON object per stdin line with a "text" field, synthesize
and play it, then write one {"ok": true} acknowledgement line to stdout.
Keep stdout reserved for protocol messages; diagnostics belong on stderr.
"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

import soundfile as sf
import torch

MODEL_ID = "v5_6_ru"
SAMPLE_RATE = 24000


def main():
    speaker = sys.argv[1] if len(sys.argv) > 1 else "xenia"
    language = sys.argv[2] if len(sys.argv) > 2 else "ru"

    if not language.lower().startswith("ru"):
        raise ValueError(f"This example worker supports Russian only, not {language!r}")

    torch.set_num_threads(4)
    model, _ = torch.hub.load(
        repo_or_dir="snakers4/silero-models",
        model="silero_tts",
        language="ru",
        speaker=MODEL_ID,
    )
    model.to(torch.device("cpu"))

    for line in sys.stdin:
        try:
            request = json.loads(line)
            text = str(request["text"])
            audio = model.apply_tts(
                text=text,
                speaker=speaker,
                sample_rate=SAMPLE_RATE,
            )

            with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as wav:
                wav_path = Path(wav.name)

            try:
                sf.write(str(wav_path), audio.numpy(), SAMPLE_RATE)
                subprocess.run(
                    ["afplay", str(wav_path)],
                    check=True,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
            finally:
                wav_path.unlink(missing_ok=True)

            print(json.dumps({"ok": True}), flush=True)
        except Exception as error:
            print(f"Silero worker error: {error}", file=sys.stderr, flush=True)
            print(json.dumps({"ok": False}), flush=True)


if __name__ == "__main__":
    main()
