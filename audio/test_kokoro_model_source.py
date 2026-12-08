import hashlib
import os
import tempfile
import types
import unittest
from unittest.mock import patch

import kokoro_model_source


class KokoroModelSourceTest(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        self.config_path = os.path.join(self.temp_dir.name, "config.json")
        self.model_path = os.path.join(self.temp_dir.name, "model.pth")
        self.voice_path = os.path.join(self.temp_dir.name, "voice.pt")
        with open(self.config_path, "w", encoding="utf-8") as file:
            file.write("{}")
        with open(self.model_path, "wb") as file:
            file.write(b"test model bytes")
        with open(self.voice_path, "wb") as file:
            file.write(b"test voice bytes")

    def _fake_modules(self, cuda_available=False, mps_available=False):
        downloads = []

        def download(*, repo_id, filename, revision):
            downloads.append((repo_id, filename, revision))
            if filename == "config.json":
                return self.config_path
            if filename == kokoro_model_source.MODEL_FILENAME:
                return self.model_path
            return self.voice_path

        class FakeModel:
            def __init__(self, **kwargs):
                self.kwargs = kwargs

            def to(self, device):
                self.device = device
                return self

            def eval(self):
                return self

        class FakePipeline:
            def __init__(self, **kwargs):
                self.kwargs = kwargs
                self.voices = {}

        fake_torch = types.SimpleNamespace(
            cuda=types.SimpleNamespace(is_available=lambda: cuda_available),
            backends=types.SimpleNamespace(
                mps=types.SimpleNamespace(is_available=lambda: mps_available)
            ),
            load=lambda path, **kwargs: ("voice", path, kwargs),
        )
        fake_hub = types.SimpleNamespace(hf_hub_download=download)
        fake_kokoro = types.ModuleType("kokoro")
        fake_kokoro.KPipeline = FakePipeline
        fake_model_module = types.ModuleType("kokoro.model")
        fake_model_module.KModel = FakeModel
        modules = {
            "torch": fake_torch,
            "huggingface_hub": fake_hub,
            "kokoro": fake_kokoro,
            "kokoro.model": fake_model_module,
        }
        return modules, downloads, FakePipeline

    def _load_with_fake_modules(self, cuda_available=False, mps_available=False):
        expected_hash = hashlib.sha256(b"test model bytes").hexdigest()
        modules, downloads, fake_pipeline = self._fake_modules(
            cuda_available=cuda_available,
            mps_available=mps_available,
        )
        with patch.object(kokoro_model_source, "MODEL_SHA256", expected_hash):
            with patch.dict("sys.modules", modules):
                pipeline = kokoro_model_source.load_pinned_pipeline("a", "af_heart")
        return pipeline, downloads, fake_pipeline

    def test_downloads_all_artifacts_from_pinned_revision_and_checks_model(self):
        pipeline, downloads, fake_pipeline = self._load_with_fake_modules()
        self.assertEqual(
            downloads,
            [
                (kokoro_model_source.MODEL_REPO, "config.json", kokoro_model_source.MODEL_REVISION),
                (kokoro_model_source.MODEL_REPO, kokoro_model_source.MODEL_FILENAME, kokoro_model_source.MODEL_REVISION),
                (kokoro_model_source.MODEL_REPO, "voices/af_heart.pt", kokoro_model_source.MODEL_REVISION),
            ],
        )
        self.assertIsInstance(pipeline, fake_pipeline)
        self.assertIn("af_heart", pipeline.voices)
        self.assertTrue(pipeline.voices["af_heart"][2]["weights_only"])

    def test_prefers_cuda_when_available(self):
        pipeline, _downloads, _fake_pipeline = self._load_with_fake_modules(
            cuda_available=True,
            mps_available=True,
        )
        self.assertEqual(pipeline.kwargs["model"].device, "cuda")

    def test_uses_mps_on_apple_silicon_when_cuda_is_unavailable(self):
        pipeline, _downloads, _fake_pipeline = self._load_with_fake_modules(
            mps_available=True,
        )
        self.assertEqual(pipeline.kwargs["model"].device, "mps")

    def test_falls_back_to_cpu_when_no_accelerator_is_available(self):
        pipeline, _downloads, _fake_pipeline = self._load_with_fake_modules()
        self.assertEqual(pipeline.kwargs["model"].device, "cpu")

    def test_rejects_model_with_unexpected_checksum_before_loading(self):
        modules, _downloads, _fake_pipeline = self._fake_modules()
        with patch.object(kokoro_model_source, "MODEL_SHA256", "0" * 64):
            with patch.dict("sys.modules", modules):
                with self.assertRaisesRegex(RuntimeError, "checksum mismatch"):
                    kokoro_model_source.load_pinned_pipeline("a", "af_heart")


if __name__ == "__main__":
    unittest.main()
