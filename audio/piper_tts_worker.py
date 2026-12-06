#!/usr/bin/env python3
"""Persistent Piper worker using SlovoKlad's JSON-lines speech protocol."""

import base64
import io
import json
import sys
import wave
from pathlib import Path

from piper_tts import PiperVoice


def main():
    if len(sys.argv) != 2:
        raise ValueError("Usage: piper_tts_worker.py /path/to/voice.onnx")

    model_path = Path(sys.argv[1])
    if not model_path.is_file():
        raise FileNotFoundError(f"Piper voice model not found: {model_path}")

    voice = PiperVoice.load(str(model_path))
    print(json.dumps({"ready": True}), flush=True)

    for line in sys.stdin:
        try:
            request = json.loads(line)
            text = str(request["text"])
            wav_buffer = io.BytesIO()
            with wave.open(wav_buffer, "wb") as wav_file:
                voice.synthesize_wav(text, wav_file)
            encoded = base64.b64encode(wav_buffer.getvalue()).decode("ascii")
            print(json.dumps({"ok": True, "audio_wav_base64": encoded}), flush=True)
        except Exception as error:
            print(f"Piper worker error: {error}", file=sys.stderr, flush=True)
            print(json.dumps({"ok": False, "error": str(error)}), flush=True)


if __name__ == "__main__":
    main()
