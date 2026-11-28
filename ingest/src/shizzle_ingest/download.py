"""One child process per download. Emit only bounded, selected metadata."""

import hashlib
import json
import math
import subprocess
import sys
from pathlib import Path

import yt_dlp
from yt_dlp.version import __version__

from .urls import canonical_url

MAX_BYTES = 2 * 1024**3
WEB_UPLOAD_MAX_SECONDS = 1800


def emit(**event):
    print(json.dumps(event, allow_nan=False), flush=True)


class QuietLogger:
    def debug(self, _message):
        pass

    def info(self, _message):
        pass

    def warning(self, _message):
        pass

    def error(self, _message):
        pass


def inspect(path: Path):
    if not path.is_file():
        raise ValueError("SOURCE_INVALID")
    if not 0 < path.stat().st_size <= MAX_BYTES:
        raise ValueError("SOURCE_SIZE")
    result = subprocess.run(
        ["ffprobe", "-v", "error", "-show_format", "-show_streams", "-of", "json", str(path)],
        capture_output=True,
        timeout=30,
    )
    if result.returncode:
        raise ValueError("SOURCE_INVALID")
    info = json.loads(result.stdout)
    duration = float(info["format"]["duration"])
    if not math.isfinite(duration) or duration <= 0:
        raise ValueError("SOURCE_INVALID")
    if not {"audio", "video"} <= {stream["codec_type"] for stream in info["streams"]}:
        raise ValueError("SOURCE_INVALID")
    if "mp4" not in info["format"]["format_name"].split(","):
        raise ValueError("SOURCE_INVALID")
    with path.open("rb") as source:
        digest = hashlib.file_digest(source, "sha256").hexdigest()
    return {
        "bytes": path.stat().st_size,
        "sha256": digest,
        "duration": duration,
        "web_upload_duration_ok": duration <= WEB_UPLOAD_MAX_SECONDS,
    }


def acquire(identifier: str, directory: Path):
    url = canonical_url(identifier)
    directory.mkdir(parents=True, exist_ok=True)
    source = directory / "source.mp4"
    receipt = directory / "source.json"
    if receipt.exists() and source.exists():
        metadata = json.loads(receipt.read_text())
        verified = inspect(source)
        if metadata.get("video_id") == identifier and metadata.get("sha256") == verified["sha256"]:
            return metadata

    def progress(info):
        total = info.get("total_bytes") or info.get("total_bytes_estimate")
        if total and info.get("status") == "downloading":
            emit(
                event="progress",
                progress=min(95, round(95 * info.get("downloaded_bytes", 0) / total, 1)),
            )

    def match(info, *, incomplete=False):
        if info.get("is_live") or info.get("live_status") == "is_upcoming":
            raise ValueError("LIVE_VIDEO")
        return None

    options = yt_dlp.parse_options(
        [
            "--ignore-config",
            "--no-plugin-dirs",
            "--no-playlist",
            "--no-progress",
            "--no-warnings",
            "--no-cache-dir",
            "--no-write-info-json",
            "-t",
            "mp4",
            "--format-sort",
            "res:1080",
            "--max-filesize",
            str(MAX_BYTES),
            "--socket-timeout",
            "30",
            "--retries",
            "3",
            "--fragment-retries",
            "3",
            "--output",
            str(directory / "source.%(ext)s"),
        ]
    ).ydl_opts
    options.update(logger=QuietLogger(), progress_hooks=[progress], match_filter=match)
    with yt_dlp.YoutubeDL(options) as downloader:
        info = downloader.extract_info(url, download=True)
    if not info or info.get("id") != identifier:
        raise ValueError("DOWNLOAD_FAILED")
    metadata = {
        "video_id": identifier,
        "title": str(info.get("title") or identifier)[:500],
        "artist": str(info.get("artist") or info.get("uploader") or "")[:300],
        "yt_dlp_version": __version__,
        **inspect(source),
    }
    temporary = receipt.with_suffix(".tmp")
    temporary.write_text(json.dumps(metadata, indent=2))
    temporary.replace(receipt)
    return metadata


def main():
    try:
        metadata = acquire(sys.argv[1], Path(sys.argv[2]))
        emit(event="complete", metadata=metadata)
    except Exception as exc:
        detail = str(exc).lower()
        code = "DOWNLOAD_FAILED"
        if "sign in" in detail or "cookies" in detail or "confirm you’re not a bot" in detail:
            code = "YOUTUBE_SIGN_IN_REQUIRED"
        elif "private video" in detail or "video unavailable" in detail or "removed" in detail:
            code = "VIDEO_UNAVAILABLE"
        elif isinstance(exc, ValueError) and str(exc) in {
            "SOURCE_SIZE",
            "LIVE_VIDEO",
            "SOURCE_INVALID",
        }:
            code = str(exc)
        emit(event="error", error_code=code)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
