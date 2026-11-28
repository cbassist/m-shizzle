# Source acquisition

This directory contains a local Docker downloader and a persistent review queue,
separate from the production processing API. Downloading does not submit RunPod
work or publish a library track.

## Start on this Mac

From the repository root:

```sh
sh ingest/start.sh
```

Open <http://127.0.0.1:8766/> and paste a YouTube URL. Or use the
[Send to Shizzle extension](../integrations/browser-extension/README.md) to bring
the current video/link to that page, then press **Download**.

The image contains yt-dlp, yt-dlp-ejs, Deno, and FFmpeg/ffprobe. Image bases are
digest-pinned and Python dependencies are locked with `uv`. The start script
runs the container with your user/group IDs so files remain accessible to you.

Queue and media: `~/Library/Application Support/Shizzle/ingest/`. Each acquisition
gets `downloads/<id>/source.mp4` and a `source.json` receipt with title, video ID,
duration, size, SHA-256 and downloader version. Set `SHIZZLE_INGEST_DATA_DIR` when
starting to choose another Docker-accessible directory. Keep one worker per
data directory. Stop with:

```sh
docker compose -f ingest/compose.yaml stop
```

State persists across container recreation; interrupted downloads return to the
queue and yt-dlp can resume partial files. Repeating a video returns the same
acquisition. Failed downloads require an explicit Retry. Host access binds only
to loopback; this service is not a phone/remote inbox yet.

## Current boundary

- Accept one video from normal, short, mobile, music, or Shorts links. Discard
  playlist/tracking parameters. Preserve the entire video, without song cuts.
- Produce MP4 with yt-dlp's MP4 preset, preferring up to 1080p. Validate audio and
  video, positive duration, size (up to 2 GiB), and SHA-256.
- Acquisition is independent of the web uploader's 30-minute limit. Longer
  completed videos can be downloaded; the receipt records whether the existing
  upload duration check would pass. No production limit was changed.
- The queue reports **Not yet in S3**. Automatic archiving and manual processing
  from that archive remain the next integration steps.
- The extension reads a URL only on a toolbar/right-click action. It cannot
  access cookies or browser history. Cookie import is not implemented in this
  first slice; the real public-video acceptance test needed none.
- Sharing from iPhone/iPad away from home needs the planned authenticated online
  inbox and Share Sheet Shortcut. This extension targets the computer running
  the worker.

No AWS or RunPod credentials enter this acquisition-only container. Follow the
repository's Studio54 credential instructions (`AGENTS.md`) for subsequent
cloud integration.

## Checks and acceptance

```sh
uv run --directory ingest pytest -q
uv run --directory ingest ruff check src tests
node --test integrations/browser-extension/test.mjs
```

On 2026-09-06 local time, the queue downloaded user-selected `mvfFv6bc23o` in
Docker: 1834.377 seconds, 167,566,222 bytes, H.264 video and stereo audio in MP4.
Full audio/video decoding completed without errors. Container recreation
preserved the file and checksum; resubmission returned the existing completed
acquisition. The Python suite passed 18 tests covering normalization,
duplicate/claim concurrency, recovery, request boundaries, and file serving.
The extension handler test passed. Runtime evidence is retained under
gitignored `output/youtube-ingest/`.

## Existing production intake

Implementation: [routes.py](../library/src/shizzle_server/api/routes.py) and
[stages.py](../library/src/shizzle_server/orchestrator/stages.py).

`POST /api/upload` accepts multipart video and optional title/artist,
saves `DATA_DIR/<job-id>/source.mp4`, computes SHA-256, and creates a pending
job. Its copy loop enforces `MAX_UPLOAD_BYTES` (default 2 GiB). A successful
duration probe exceeding `MAX_DURATION_SECONDS` (1800) is rejected;
probe failures currently fall through to pipeline validation. The multipart
parser receives the upload before that copy loop runs.

In cloud mode, the downloading stage uploads the source to
`sources/<track-id>/source.mp4` in S3 and advances to RunPod dispatch.
See the [architecture](../docs/architecture.md).

`POST /api/submit-url` validates an HTTP(S) URL and creates a job. The downloading
stage then fails with `YTDLP_BLOCKED`; this local worker does not change that
production endpoint. Upload remains the production intake path.

See [Setup](../docs/SETUP.md) and [Testing](../docs/TESTING.md).
A successful upload response proves job creation, not separation or publication.
