#!/usr/bin/env python3
"""Persistent Silero v5.6 Russian TTS worker for SlovoKlad.

Protocol: read one JSON object per stdin line with a "text" field, synthesize
a WAV in memory, then write one JSON response containing the base64-encoded WAV.
Ruby handles playback through SlovoKlad's existing native_audio library.
Keep stdout reserved for protocol messages; worker errors are reported on stderr.
"""

import base64
import io
import json
import sys

from tts_worker_protocol import parse_text_request, read_request_lines

import soundfile as sf
import torch

MODEL_ID = "v5_6_ru"
SAMPLE_RATE = 24000
# Keep the worker on the same pinned upstream Hub source as the installer.
MODEL_REPO = "snakers4/silero-models:e382298387332f2bf461fe6eadfde99104611b0c"


def main():
    speaker = sys.argv[1] if len(sys.argv) > 1 else "xenia"
    language = sys.argv[2] if len(sys.argv) > 2 else "ru"

    if not language.lower().startswith("ru"):
        raise ValueError(f"This example worker supports Russian only, not {language!r}")

    torch.set_num_threads(4)
    model, _ = torch.hub.load(
        repo_or_dir=MODEL_REPO,
        model="silero_tts",
        language="ru",
        speaker=MODEL_ID,
        trust_repo=True,
    )
    model.to(torch.device("cpu"))
    print(json.dumps({"ready": True}), flush=True)

    for line in read_request_lines(sys.stdin.buffer):
        try:
            text = parse_text_request(line)
            audio = model.apply_tts(
                text=text,
                speaker=speaker,
                sample_rate=SAMPLE_RATE,
            )
            wav_buffer = io.BytesIO()
            sf.write(
                wav_buffer,
                audio.numpy(),
                SAMPLE_RATE,
                format="WAV",
                subtype="PCM_16",
            )
            wav_data = wav_buffer.getvalue()
            encoded_audio = base64.b64encode(wav_data).decode("ascii")
            print(
                json.dumps({"ok": True, "audio_wav_base64": encoded_audio}),
                flush=True,
            )
        except Exception as error:
            print(f"Silero worker error: {error}", file=sys.stderr, flush=True)
            print(json.dumps({"ok": False, "error": str(error)}), flush=True)


if __name__ == "__main__":
    main()
