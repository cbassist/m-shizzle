"""Apply the repository's decoded-mix measurement to a local candidate."""

import argparse
import json
import subprocess
from pathlib import Path

from shizzle_server.publish.audio_quality import (
    build_six_stem_mix_filter,
    parse_mix_quality,
)
from shizzle_server.publish.delivery_profile import CANONICAL_STEM_IDS


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    manifest = json.loads(args.manifest.read_text())
    by_role = {stem["id"]: stem for stem in manifest["stems"]}
    if set(by_role) != set(CANONICAL_STEM_IDS):
        raise ValueError("Expected six canonical stems")
    base = ["ffmpeg", "-nostdin", "-hide_banner"]
    gains = []
    for role in CANONICAL_STEM_IDS:
        stem = by_role[role]
        path = (args.manifest.parent / stem["file"]).resolve()
        if not path.is_relative_to(args.manifest.parent.resolve()):
            raise ValueError("Stem path escapes candidate")
        base += ["-i", str(path)]
        gains.append(float(stem.get("default_gain_db", 0)))
    report = {"source": "local candidate, not cloud playback",
              "procedure": "docs/TESTING.md; ops/measure_delivery_audio_quality.py",
              "duration_seconds": manifest["duration"], "gain_dbs": gains,
              "measurements": {}}
    for name, headroom in (("web_default_before_limiter", -3.0),
                           ("native_at_unity_master", 0.0)):
        command = base + ["-filter_complex", build_six_stem_mix_filter(
            gains, master_headroom_db=headroom), "-map", "[out_ebu]", "-map",
            "[out_stats]", "-f", "null", "-"]
        result = subprocess.run(command, capture_output=True, text=True, timeout=1800)
        if result.returncode:
            raise RuntimeError(result.stderr[-1000:])
        report["measurements"][name] = parse_mix_quality(result.stderr).as_dict()
    args.report.write_text(json.dumps(report, indent=2, allow_nan=False))
    print(json.dumps(report, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
