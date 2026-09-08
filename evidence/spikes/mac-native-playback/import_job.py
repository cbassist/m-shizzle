"""Durable, local-only Mac import runner. No cloud credentials or catalog writes."""
import argparse
import fcntl
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
MAX_BYTES = 2 * 1024**3


def write_state(directory, **changes):
    path = directory / "job.json"
    state = json.loads(path.read_text())
    state.update(changes, updated_at=time.time())
    temporary = directory / "job.tmp"
    temporary.write_text(json.dumps(state, indent=2))
    temporary.replace(path)


def local_api(path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request("http://127.0.0.1:8766" + path, data=data,
        headers={"Content-Type": "application/json", "X-Shizzle-Client": "local-queue"})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def copy_bounded(source, target):
    total = 0
    with target.open("xb") as output:
        while chunk := source.read(1024 * 1024):
            total += len(chunk)
            if total > MAX_BYTES:
                raise ValueError("Video exceeds the 2 GiB limit.")
            output.write(chunk)


def run(directory):
    state = json.loads((directory / "job.json").read_text())
    write_state(directory, worker_pid=os.getpid())
    # Serialize across app restarts as well as multiple app instances.
    with (directory.parent / "worker.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            source = directory / "source.mp4"
            if state.get("url"):
                write_state(directory, stage="downloading", message="Downloading YouTube video on this Mac")
                acquisition = local_api("/api/acquisitions", {"url": state["url"]})
                deadline = time.monotonic() + 3700
                while acquisition["state"] != "downloaded":
                    if acquisition["state"] == "failed":
                        raise ValueError("YouTube download failed. Open the source inbox to inspect or retry it.")
                    if time.monotonic() >= deadline:
                        raise ValueError("Download is still pending. Inspect the source inbox before retrying.")
                    time.sleep(2)
                    entries = local_api("/api/acquisitions")["acquisitions"]
                    acquisition = next(item for item in entries if item["id"] == acquisition["id"])
                with urllib.request.urlopen("http://127.0.0.1:8766/api/acquisitions/" + acquisition["id"] + "/source", timeout=120) as response:
                    copy_bounded(response, source)
            else:
                write_state(directory, stage="copying", message="Copying source video")
                with Path(state["file"]).open("rb") as original:
                    copy_bounded(original, source)
            probe = subprocess.run(["ffprobe", "-v", "error", "-show_format", "-show_streams", "-of", "json", str(source)], check=True, capture_output=True, text=True)
            media = json.loads(probe.stdout)
            duration = float(media["format"]["duration"])
            types = {stream["codec_type"] for stream in media["streams"]}
            if not 0 < duration <= 1800 or not {"audio", "video"} <= types:
                raise ValueError("Choose a video with audio, up to 30 minutes long.")
            write_state(directory, stage="splitting", message="Separating six stems on the Mac GPU")
            split_python = ROOT / "evidence/spikes/mac-stem-separation/.venv/bin/python"
            library_python = ROOT / "library/.venv/bin/python"
            if not split_python.exists() or not library_python.exists():
                raise ValueError("Local processing environments are missing. See the Mac player setup guide.")
            with (directory / "processing.log").open("w") as log:
                subprocess.run([str(split_python), str(ROOT / "evidence/spikes/mac-stem-separation/prove.py"), str(source), str(directory / "lossless"), "--device", "mps"], check=True, stdout=log, stderr=log)
                write_state(directory, stage="verifying", message="Verifying stems and preparing native / web media")
                subprocess.run([str(library_python), str(Path(__file__).resolve()), "--convert", str(directory)], check=True, stdout=log, stderr=log)
            write_state(directory, stage="local_ready", message="Ready on this Mac · shared-library publication unavailable", manifest=str(directory / "delivery/manifest.json"), publication="pending_server_support")
        except ValueError as error:
            write_state(directory, stage="failed", message=str(error))
        except Exception:
            # Do not put raw process/network exceptions or URLs into UI receipts.
            write_state(directory, stage="failed", message="Local import failed. Check processing.log or the source inbox.")


def convert(directory):
    sys.path.insert(0, str(ROOT / "library/src"))
    from shizzle_server.publish.lossless_intake import load_and_verify_package, transform
    state = json.loads((directory / "job.json").read_text())
    package = load_and_verify_package(directory / "lossless")
    manifest = transform(package, directory / "source.mp4", directory / "delivery", state["title"], state["artist"])
    (directory / "delivery/manifest.json").write_text(json.dumps(manifest, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--convert", action="store_true")
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    # Finder launches have a minimal PATH. Use installed tools without changing
    # shell profiles or installing anything globally.
    os.environ["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + os.environ.get("PATH", "/usr/bin:/bin")
    if args.convert:
        convert(args.directory)
    else:
        run(args.directory)


if __name__ == "__main__":
    main()
