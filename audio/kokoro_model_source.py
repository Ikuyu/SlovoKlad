"""Load Kokoro artifacts from a reviewed, immutable Hugging Face revision."""

import hashlib

MODEL_REPO = "hexgrad/Kokoro-82M"
MODEL_REVISION = "ed43a87ac78103dc9af46d33fc9f4414951c9493"
MODEL_FILENAME = "kokoro-v1_0.pth"
MODEL_SHA256 = "496dba118d1a58f5f3db2efc88dbdc216e0483fc89fe6e47ee1f2c53f18ad1e4"


def _sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as model_file:
        for chunk in iter(lambda: model_file.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _select_device(torch):
    """Prefer CUDA, then Apple Silicon MPS, then CPU."""
    if torch.cuda.is_available():
        return "cuda"
    mps = getattr(getattr(torch, "backends", None), "mps", None)
    if mps is not None and mps.is_available():
        return "mps"
    return "cpu"


def load_pinned_pipeline(language, voice):
    """Build a Kokoro 0.9.4 pipeline without mutable model/voice references."""
    import torch
    from huggingface_hub import hf_hub_download
    from kokoro import KPipeline
    from kokoro.model import KModel

    config_path = hf_hub_download(
        repo_id=MODEL_REPO,
        filename="config.json",
        revision=MODEL_REVISION,
    )
    model_path = hf_hub_download(
        repo_id=MODEL_REPO,
        filename=MODEL_FILENAME,
        revision=MODEL_REVISION,
    )
    actual_sha256 = _sha256_file(model_path)
    if actual_sha256 != MODEL_SHA256:
        raise RuntimeError(
            "Kokoro model checksum mismatch: expected "
            f"{MODEL_SHA256}, got {actual_sha256}"
        )

    device = _select_device(torch)
    model = KModel(
        repo_id=MODEL_REPO,
        config=config_path,
        model=model_path,
    ).to(device).eval()
    pipeline = KPipeline(
        lang_code=language,
        repo_id=MODEL_REPO,
        model=model,
    )

    voice_path = hf_hub_download(
        repo_id=MODEL_REPO,
        filename=f"voices/{voice}.pt",
        revision=MODEL_REVISION,
    )
    # Populate the exact cache key used by KPipeline.__call__, so it does not
    # perform a second, unpinned voice download.
    pipeline.voices[voice] = torch.load(
        voice_path,
        map_location="cpu",
        weights_only=True,
    )
    return pipeline
