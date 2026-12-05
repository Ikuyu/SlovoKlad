#!/usr/bin/env python3
"""Persistent Silero v5.6 Russian TTS worker for SlovoKlad.

Protocol: read one JSON object per stdin line with a "text" field, synthesize
and play it, then write one {"ok": true} acknowledgement line to stdout.
Keep stdout reserved for protocol messages; diagnostics and timings go to stderr
and to /tmp/slovoklad-silero-timing.log (or SLOVOKLAD_TTS_LOG).
"""

import json
import os
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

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
            log_file.write(line + "\\n")
    except OSError as error:
        print(f"Could not write TTS timing log {LOG_PATH}: {error}", file=sys.stderr, flush=True)


def main():
    speaker = sys.argv[1] if len(sys.argv) > 1 else "xenia"
    language = sys.argv[2] if len(sys.argv) > 2 else "ru"

    if not language.lower().startswith("ru"):
        raise ValueError(f"This example worker supports Russian only, not {language!r}")

    torch.set_num_threads(4)
    model_load_started = time.perf_counter()
    log_event("model_load_started", log_path=str(LOG_PATH), speaker=speaker)
    model, _ = torch.hub.load(
        repo_or_dir="snakers4/silero-models",
        model="silero_tts",
        language="ru",
        speaker=MODEL_ID,
    )
    model.to(torch.device("cpu"))
    log_event(
        "model_load_finished",
        model_load_seconds=round(time.perf_counter() - model_load_started, 3),
    )

    for line in sys.stdin:
        request_started = time.perf_counter()
        wav_path = None
        try:
            request = json.loads(line)
            text = str(request["text"])
            log_event("request_received", request_started, text_length=len(text))

            synthesis_started = time.perf_counter()
            log_event("synthesis_started", request_started)
            audio = model.apply_tts(
                text=text,
                speaker=speaker,
                sample_rate=SAMPLE_RATE,
            )
            log_event(
                "synthesis_finished",
                request_started,
                synthesis_seconds=round(time.perf_counter() - synthesis_started, 3),
                audio_seconds=round(len(audio) / SAMPLE_RATE, 3),
            )

            with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as wav:
                wav_path = Path(wav.name)

            write_started = time.perf_counter()
            sf.write(str(wav_path), audio.numpy(), SAMPLE_RATE)
            log_event(
                "wav_write_finished",
                request_started,
                wav_write_seconds=round(time.perf_counter() - write_started, 3),
            )

            playback_started = time.perf_counter()
            log_event("playback_started", request_started)
            subprocess.run(
                ["afplay", str(wav_path)],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            log_event(
                "playback_finished",
                request_started,
                playback_seconds=round(time.perf_counter() - playback_started, 3),
                total_request_seconds=round(time.perf_counter() - request_started, 3),
            )

            print(json.dumps({"ok": True}), flush=True)
        except Exception as error:
            log_event(
                "request_failed",
                request_started,
                error=f"{type(error).__name__}: {error}",
                total_request_seconds=round(time.perf_counter() - request_started, 3),
            )
            print(f"Silero worker error: {error}", file=sys.stderr, flush=True)
            print(json.dumps({"ok": False}), flush=True)
        finally:
            if wav_path is not None:
                wav_path.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
