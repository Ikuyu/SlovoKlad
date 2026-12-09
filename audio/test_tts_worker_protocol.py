import io
import json
import unittest
from pathlib import Path

from tts_worker_protocol import (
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
    def test_reads_multiple_bounded_request_lines(self):
        stream = io.BytesIO(b'{"text":"hello"}\n{"text":"world"}\n')
        self.assertEqual(list(read_request_lines(stream)), [
            b'{"text":"hello"}\n',
            b'{"text":"world"}\n',
        ])

    def test_rejects_oversized_request_line(self):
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

    def test_kokoro_worker_uses_both_pinned_loader_and_bounded_protocol(self):
        worker = (Path(__file__).resolve().parent / "kokoro_tts_worker.py").read_text(encoding="utf-8")
        self.assertIn("from kokoro_model_source import load_pinned_pipeline", worker)
        self.assertIn("from tts_worker_protocol import parse_text_request, read_request_lines", worker)
        self.assertIn("pipeline = load_pinned_pipeline(LANGUAGE_CODE, VOICE)", worker)
        self.assertIn("for line in read_request_lines(sys.stdin.buffer):", worker)
        self.assertIn("text = parse_text_request(line)", worker)

    def test_installer_copies_both_pinned_loader_and_protocol(self):
        installer = (Path(__file__).resolve().parent / "tts" / "kokoro_installer.rb").read_text(encoding="utf-8")
        self.assertIn("source_loader = File.expand_path('../kokoro_model_source.py', __dir__)", installer)
        self.assertIn("source_protocol = File.expand_path('../tts_worker_protocol.py', __dir__)", installer)
        self.assertIn("FileUtils.cp(source_loader, File.join(root, 'kokoro_model_source.py'))", installer)
        self.assertIn("FileUtils.cp(source_protocol, File.join(root, 'tts_worker_protocol.py'))", installer)


    def test_silero_worker_uses_bounded_protocol(self):
        worker = (Path(__file__).resolve().parent / "silero_tts_worker.py").read_text(encoding="utf-8")
        self.assertIn("from tts_worker_protocol import parse_text_request, read_request_lines", worker)
        self.assertIn("for line in read_request_lines(sys.stdin.buffer):", worker)
        self.assertIn("text = parse_text_request(line)", worker)

    def test_piper_worker_uses_bounded_protocol(self):
        worker = (Path(__file__).resolve().parent / "piper_tts_worker.py").read_text(encoding="utf-8")
        self.assertIn("from tts_worker_protocol import parse_text_request, read_request_lines", worker)
        self.assertIn("for line in read_request_lines(sys.stdin.buffer):", worker)
        self.assertIn("text = parse_text_request(line)", worker)

    def test_silero_installer_copies_shared_protocol(self):
        installer = (Path(__file__).resolve().parent / "tts" / "silero_installer.rb").read_text(encoding="utf-8")
        self.assertIn("source_protocol = File.expand_path('../tts_worker_protocol.py', __dir__)", installer)
        self.assertIn("FileUtils.cp(source_protocol, File.join(root, 'tts_worker_protocol.py'))", installer)

    def test_piper_installer_copies_shared_protocol(self):
        installer = (Path(__file__).resolve().parent / "tts" / "piper_installer.rb").read_text(encoding="utf-8")
        self.assertIn("source_protocol = File.expand_path('../tts_worker_protocol.py', __dir__)", installer)
        self.assertIn("FileUtils.cp(source_protocol, File.join(root, 'tts_worker_protocol.py'))", installer)


if __name__ == "__main__":
    unittest.main()
