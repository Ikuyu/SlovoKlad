import io
import json
import unittest
from pathlib import Path

from audio.tts_worker_protocol import (
    MAX_REQUEST_LINE_BYTES,
    MAX_SPEECH_TEXT_CHARS,
    parse_text_request,
    read_request_lines,
)


class BoundedReadStream:
    def __init__(self, data):
        self.stream = io.BytesIO(data)
        self.requested_sizes = []

    def readline(self, size=-1):
        self.requested_sizes.append(size)
        return self.stream.readline(size)


class TTSWorkerProtocolTest(unittest.TestCase):
    def test_installers_copy_the_shared_protocol_beside_each_worker(self):
        repository_root = Path(__file__).resolve().parents[1]
        installer_paths = (
            "audio/tts/piper_installer.rb",
            "audio/tts/kokoro_installer.rb",
            "audio/tts/silero_installer.rb",
        )
        for relative_path in installer_paths:
            with self.subTest(installer=relative_path):
                source = (repository_root / relative_path).read_text(encoding="utf-8")
                self.assertIn("source_protocol = File.expand_path('../tts_worker_protocol.py', __dir__)", source)
                self.assertIn(
                    "FileUtils.cp(source_protocol, File.join(root, 'tts_worker_protocol.py'))",
                    source,
                )

    def test_silero_installer_warmup_uses_the_pinned_upstream_revision(self):
        repository_root = Path(__file__).resolve().parents[1]
        source = (repository_root / "audio" / "tts" / "silero_installer.rb").read_text(encoding="utf-8")
        self.assertIn("SILERO_MODELS_REF = 'e382298387332f2bf461fe6eadfde99104611b0c'.freeze", source)
        self.assertIn('repo_or_dir="snakers4/silero-models:#{SILERO_MODELS_REF}"', source)

    def test_reads_multiple_bounded_request_lines(self):
        stream = io.BytesIO(b'{"text":"hello"}\n{"text":"world"}\n')
        self.assertEqual(list(read_request_lines(stream)), [
            b'{"text":"hello"}\n',
            b'{"text":"world"}\n',
        ])

    def test_rejects_oversized_request_line_before_reading_it_all(self):
        stream = io.BytesIO(b"x" * (MAX_REQUEST_LINE_BYTES + 10) + b"\n")
        with self.assertRaisesRegex(ValueError, "maximum line size"):
            list(read_request_lines(stream))

    def test_each_stream_read_is_explicitly_bounded(self):
        stream = BoundedReadStream(b'{"text":"hello"}\n')
        self.assertEqual(list(read_request_lines(stream)), [b'{"text":"hello"}\n'])
        self.assertTrue(stream.requested_sizes)
        self.assertTrue(all(size == MAX_REQUEST_LINE_BYTES + 1 for size in stream.requested_sizes))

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

    def test_rejects_non_object_json(self):
        with self.assertRaisesRegex(ValueError, "JSON object"):
            parse_text_request(b'["not", "an", "object"]')

    def test_rejects_invalid_utf8(self):
        with self.assertRaises(UnicodeDecodeError):
            parse_text_request(b'{"text":"\xff"}')


if __name__ == "__main__":
    unittest.main()
