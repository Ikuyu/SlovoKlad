#!/usr/bin/env python3
"""Persistent Kokoro worker using SlovoKlad's JSON-lines speech protocol."""

import base64
import io
import json
import os
import sys

from tts_worker_protocol import parse_text_request, read_request_lines

if len(sys.argv) != 4:
    raise ValueError("Usage: kokoro_tts_worker.py LANGUAGE_CODE VOICE HF_CACHE")

LANGUAGE_CODE, VOICE, CACHE_ROOT = sys.argv[1:4]
os.environ["HF_HOME"] = CACHE_ROOT
# Kokoro's own pipeline uses MPS on Apple Silicon when fallback is enabled.
os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")

import numpy as np
import soundfile as sf
from kokoro import KPipeline

SAMPLE_RATE = 24000


def main():
    pipeline = KPipeline(lang_code=LANGUAGE_CODE)
    pipeline.load_voice(VOICE)
    print(json.dumps({"ready": True}), flush=True)

    for line in read_request_lines(sys.stdin.buffer):
        try:
            text = parse_text_request(line)
            chunks = [
                result.audio.detach().cpu().numpy()
                if hasattr(result.audio, "detach")
                else np.asarray(result.audio)
                for result in pipeline(text, voice=VOICE, split_pattern=r"\n+")
                if result.audio is not None
            ]
            if not chunks:
                raise ValueError("Kokoro returned no audio for the supplied text.")
            audio = np.concatenate(chunks)
            wav_buffer = io.BytesIO()
            sf.write(wav_buffer, audio, SAMPLE_RATE, format="WAV", subtype="PCM_16")
            encoded = base64.b64encode(wav_buffer.getvalue()).decode("ascii")
            print(json.dumps({"ok": True, "audio_wav_base64": encoded}), flush=True)
        except Exception as error:
            print(f"Kokoro worker error: {error}", file=sys.stderr, flush=True)
            print(json.dumps({"ok": False, "error": str(error)}), flush=True)


if __name__ == "__main__":
    main()
