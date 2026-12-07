import io
import json
import unittest

from audio.tts_worker_protocol import (
    MAX_REQUEST_LINE_BYTES,
    MAX_SPEECH_TEXT_CHARS,
    parse_text_request,
    read_request_lines,
)


class TTSWorkerProtocolTest(unittest.TestCase):
    def test_reads_multiple_bounded_request_lines(self):
        stream = io.BytesIO(b'{"text":"hello"}\\n{"text":"world"}\\n')
        self.assertEqual(list(read_request_lines(stream)), [
            b'{"text":"hello"}\\n',
            b'{"text":"world"}\\n',
        ])

    def test_rejects_oversized_request_line_before_reading_it_all(self):
        stream = io.BytesIO(b"x" * (MAX_REQUEST_LINE_BYTES + 10) + b"\\n")
        with self.assertRaisesRegex(ValueError, "maximum line size"):
            list(read_request_lines(stream))

    def test_accepts_text_at_character_limit(self):
        text = "a" * MAX_SPEECH_TEXT_CHARS
        self.assertEqual(parse_text_request(json.dumps({"text": text}).encode()), text)

    def test_rejects_text_over_character_limit(self):
        text = "a" * (MAX_SPEECH_TEXT_CHARS + 1)
        with self.assertRaisesRegex(ValueError, "10,000 characters"):
            parse_text_request(json.dumps({"text": text}).encode())

    def test_rejects_non_string_text(self):
        with self.assertRaisesRegex(ValueError, "must be a string"):
            parse_text_request(b'{"text":123}')


if __name__ == "__main__":
    unittest.main()
