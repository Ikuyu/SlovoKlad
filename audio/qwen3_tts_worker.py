#!/usr/bin/env python3
"""Persistent Qwen3-TTS worker using SlovoKlad's JSON-lines protocol."""

import base64
import io
import json
import os
import sys
from contextlib import contextmanager, redirect_stdout


@contextmanager
def redirect_library_output():
    """Redirect Python and native stdout output away from the JSON-lines pipe."""
    sys.stdout.flush()
    saved_stdout_fd = os.dup(1)
    try:
        os.dup2(2, 1)
        with redirect_stdout(sys.stderr):
            yield
    finally:
        sys.stdout.flush()
        os.dup2(saved_stdout_fd, 1)
        os.close(saved_stdout_fd)


if len(sys.argv) != 4:
    raise ValueError("Usage: qwen3_tts_worker.py LANGUAGE SPEAKER HF_CACHE")

LANGUAGE, SPEAKER, CACHE_ROOT = sys.argv[1:4]
os.environ["HF_HOME"] = CACHE_ROOT

# Import-time progress output from dependencies must not enter the protocol.
with redirect_library_output():
    import soundfile as sf
    from qwen_tts import Qwen3TTSModel

MODEL_ID = "Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice"


def main():
    with redirect_library_output():
        model = Qwen3TTSModel.from_pretrained(MODEL_ID)

    # stdout is reserved exclusively for JSON-lines protocol messages.
    print(json.dumps({"ready": True}), flush=True)

    for line in sys.stdin:
        try:
            request = json.loads(line)
            text = str(request["text"])
            with redirect_library_output():
                wavs, sample_rate = model.generate_custom_voice(
                    text=text,
                    language=LANGUAGE,
                    speaker=SPEAKER,
                )
            wav_buffer = io.BytesIO()
            sf.write(wav_buffer, wavs[0], sample_rate, format="WAV", subtype="PCM_16")
            encoded = base64.b64encode(wav_buffer.getvalue()).decode("ascii")
            print(json.dumps({"ok": True, "audio_wav_base64": encoded}), flush=True)
        except Exception as error:
            print(f"Qwen3-TTS worker error: {error}", file=sys.stderr, flush=True)
            print(json.dumps({"ok": False, "error": str(error)}), flush=True)


if __name__ == "__main__":
    main()
