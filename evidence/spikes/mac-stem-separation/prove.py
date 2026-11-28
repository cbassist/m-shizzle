"""One real source -> six lossless stems on this Mac. No cloud operations."""

import argparse
import importlib.metadata
import json
import random
import resource
import subprocess
import sys
import time
import uuid
from pathlib import Path

import jsonschema
import numpy as np
import soundfile as sf
import torch
from demucs.apply import apply_model
from demucs.pretrained import get_model

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "stemsplit"))
from lossless_worker import (  # noqa: E402
    MODEL_NAME,
    ROLES,
    SEPARATOR_TO_ROLE,
    build_handoff,
    sha256_file,
    write_stems,
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--device", choices=("mps", "cpu"), default="mps")
    parser.add_argument("--start", type=float, default=0)
    parser.add_argument("--seconds", type=float)
    args = parser.parse_args()
    if args.start < 0 or (args.seconds is not None and args.seconds <= 0):
        parser.error("start must be nonnegative and seconds must be positive")
    if args.device == "mps" and not torch.backends.mps.is_available():
        raise RuntimeError("Apple GPU unavailable; refusing a silent CPU substitute")

    args.output.mkdir(parents=True, exist_ok=False)
    timings = {}
    started = time.monotonic()
    torch.hub.set_dir(str(ROOT / "output/mac-stem-separation/torch"))
    torch.manual_seed(0)
    random.seed(0)
    np.random.seed(0)

    print(f"[extract] {args.source.name}, start={args.start}, seconds={args.seconds}", flush=True)
    audio = args.output / "input.wav"
    command = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-ss", str(args.start),
               "-i", str(args.source), "-map", "0:a:0", "-vn"]
    if args.seconds is not None:
        command += ["-t", str(args.seconds)]
    command += ["-ac", "2", "-ar", "44100", "-c:a", "pcm_f32le", str(audio)]
    subprocess.run(command, check=True)
    timings["extract_seconds"] = time.monotonic() - started

    loading = time.monotonic()
    model = get_model(MODEL_NAME).eval()
    model.to(args.device)
    if args.device == "mps":
        torch.mps.synchronize()
    model_device = next(model.parameters()).device
    actual_device = str(model_device)
    assert model_device.type == args.device, actual_device
    assert model.samplerate == 44100 and model.audio_channels == 2
    timings["model_load_seconds"] = time.monotonic() - loading
    print(f"[model] {MODEL_NAME} on {actual_device}, sources={model.sources}", flush=True)

    pcm, sample_rate = sf.read(audio, dtype="float32", always_2d=True)
    assert sample_rate == model.samplerate
    wav = torch.from_numpy(pcm.T.copy())
    ref = wav.mean(0)
    mean, scale = ref.mean(), ref.std()
    if not torch.isfinite(scale) or scale <= 0:
        raise RuntimeError("Input has no usable audio variation")
    wav = (wav - mean) / scale
    # Demucs 4.0.1 exposes apply_model, not the newer Separator API. This
    # follows the repository's float-preserving audio_processing.py path.
    settings = {"shifts": 1, "split": True, "overlap": 0.25,
                "segment": 7, "num_workers": 0}
    separating = time.monotonic()
    with torch.inference_mode():
        separated = apply_model(model, wav[None], device=args.device,
                                progress=True, **settings)[0]
    if args.device == "mps":
        torch.mps.synchronize()
    timings["separation_seconds"] = time.monotonic() - separating
    separated = (separated.cpu() * scale + mean).numpy()
    stems = {SEPARATOR_TO_ROLE[name]: tensor.T.astype(np.float32, copy=False)
             for name, tensor in zip(model.sources, separated, strict=True)}
    assert set(stems) == set(ROLES)
    assert all(s.shape == pcm.shape and np.isfinite(s).all() for s in stems.values())

    writing = time.monotonic()
    paths = write_stems(stems, args.output / "stems", lambda s: print(f"[{s}]", flush=True))
    versions = {name: importlib.metadata.version(name) for name in
                ("demucs", "torch", "torchaudio", "numpy", "soundfile")}
    handoff = build_handoff(
        str(uuid.uuid4()), 1, "local/input.wav", sha256_file(audio),
        versions["demucs"], f"native-poc:sha256:{sha256_file(Path(__file__))}",
        len(pcm), paths,
    )
    schema = json.loads((ROOT / "interfaces/lossless-stem-v1/schema.json").read_text())
    jsonschema.Draft202012Validator(schema).validate(handoff)
    checks = []
    for entry in handoff["stems"]:
        path = args.output / entry["file"]
        decoded, rate = sf.read(path, dtype="float32", always_2d=True)
        info = sf.info(path)
        assert info.format == "WAV" and info.subtype == "FLOAT"
        assert rate == 44100 and decoded.shape == pcm.shape
        assert np.array_equal(decoded, stems[entry["role"]])
        assert path.stat().st_size == entry["bytes"]
        assert sha256_file(path) == entry["sha256"]
        checks.append({"role": entry["role"], "frames": len(decoded), "channels": 2,
                       "peak": float(np.max(np.abs(decoded))),
                       "rms": float(np.sqrt(np.mean(decoded.astype(np.float64) ** 2))),
                       "bytes": entry["bytes"], "sha256": entry["sha256"],
                       "float_samples_preserved": True})
    timings["write_verify_seconds"] = time.monotonic() - writing
    duration = len(pcm) / sample_rate
    timings["total_seconds"] = time.monotonic() - started
    timings["separation_realtime_factor"] = timings["separation_seconds"] / duration
    timings["total_realtime_factor"] = timings["total_seconds"] / duration
    report = {
        "status": "passed", "device": actual_device, "versions": versions,
        "source": str(args.source.resolve()), "source_sha256": sha256_file(args.source),
        "start_seconds": args.start, "duration_seconds": duration,
        "input_sample_count": len(pcm), "model": MODEL_NAME,
        "settings": settings, "timings": timings,
        "max_process_rss_bytes": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
        "mps_allocated_bytes_at_end": torch.mps.current_allocated_memory() if args.device == "mps" else None,
        "mps_driver_bytes_at_end": torch.mps.driver_allocated_memory() if args.device == "mps" else None,
        "weights": [{"file": p.name, "sha256": sha256_file(p)} for p in
                    sorted((Path(torch.hub.get_dir()) / "checkpoints").glob("*.th"))],
        "stems": checks, "schema_valid": True,
        "listening_verified": False, "published": False,
    }
    (args.output / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False))
    # A fresh attempt is complete only after every stem was read and checked.
    (args.output / "handoff.json").write_text(json.dumps(handoff, indent=2, allow_nan=False))
    print(json.dumps({"status": "passed", "duration": duration, "timings": timings,
                      "output": str(args.output.resolve())}, indent=2), flush=True)


if __name__ == "__main__":
    main()
