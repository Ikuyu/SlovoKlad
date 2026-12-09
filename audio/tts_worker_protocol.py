"""Input validation shared by SlovoKlad's persistent TTS workers."""

import json

MAX_REQUEST_LINE_BYTES = 64 * 1024
MAX_SPEECH_TEXT_CHARS = 10_000


def read_request_lines(stream):
    """Yield bounded UTF-8 JSON-lines from a binary stream."""
    while True:
        line = stream.readline(MAX_REQUEST_LINE_BYTES + 1)
        if not line:
            return
        if len(line) > MAX_REQUEST_LINE_BYTES:
            raise ValueError("TTS request exceeds the maximum line size.")
        yield line


def parse_text_request(line):
    """Decode a request and validate its speech text before synthesis."""
    request = json.loads(line.decode("utf-8"))
    if not isinstance(request, dict):
        raise ValueError("TTS request must be a JSON object.")
    text = request.get("text")
    if not isinstance(text, str):
        raise ValueError("TTS request text must be a string.")
    if len(text) > MAX_SPEECH_TEXT_CHARS:
        raise ValueError("TTS request text exceeds 10,000 characters.")
    return text
