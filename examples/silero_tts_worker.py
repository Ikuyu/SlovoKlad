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

import soundfile as sf
import torch

MODEL_ID = "v5_6_ru"
SAMPLE_RATE = 24000
LOG_PATH = Path(os.environ.get(
    "SLOVOKLAD_TTS_LOG",
    "/tmp/slovoklad-silero-timing.log",
))


def log_event(event, request_started=None, **details):
    """Write diagnostics without interfering with the worker's JSON protocol."""
    now = time.perf_counter()
    record = {
        "timestamp": datetime.now(timezone.utc).isoformat(timespec="milliseconds"),
        "event": event,
    }
    if request_started is not None:
        record["request_elapsed_seconds"] = round(now - request_started, 3)
    record.update(details)

    line = json.dumps(record, ensure_ascii=False)
    print(line, file=sys.stderr, flush=True)
    try:
        with LOG_PATH.open("a", encoding="utf-8") as log_file:
            log_file.write(line + "\n")
    except OSError as error:
        print(f"Could not write TTS timing log {LOG_PATH}: {error}", file=sys.stderr, flush=True)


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
