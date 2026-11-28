# Prove local six-stem separation, then reuse the web app

Status: initial local proof passed, 2026-09-06 local. A 60-second real music
excerpt separated in 11.0 seconds; a complete 255.9-second track separated in
18.2 seconds on the Mac GPU. Both produced six verified lossless stems. The
whole Star Wars song also passed the existing intake and browser-delivery
audits and was loaded in the native player for listening. S3 publication is
still pending. See
[measured results and reproduction](../evidence/spikes/mac-stem-separation/README.md).
The immediate scope is now the
[one-song acceptance handoff](mac-one-song-acceptance-handoff.md): run the
prescribed tests on the complete Star Wars output in both players, then stop
and report. That handoff supersedes the exploratory test sequence below;
CPU comparisons, extra excerpts, repeated benchmarks, and application feature
work are outside the next task. Reviewed starting checkout `b14298c` plus the
prototype work retained on `codex/mac-youtube-ingest`.

## Outcome

Run the existing six-stem separation model on this Mac, produce the existing
shared file formats, and measure whether processing is practical. Once proven,
reuse `player/` for the local app: the same library, mixer, remote controls, and
source dialog, with a link input connected to the local downloader. The local
worker replaces RunPod for selected jobs. RunPod remains an explicit alternative.

The shared library API remains the catalog authority. S3 stores original
downloads and finished packages; local queues and media caches do not become a
second library. Saving a link downloads and archives it. **Process** or an
explicit **Download and process** action starts separation; receiving a shared
link alone does not authorize paid processing.

## Verified starting point

- This Mac mini has an M4 Pro, 12 CPU cores, 16 GPU cores, and 24 GB unified
  memory; macOS 26.6.2. `uv`, Docker, FFmpeg, and ffprobe are already on PATH.
  PyTorch/Demucs compatibility and real GPU execution passed in the isolated
  proof environment described in the measured results.
- [`lossless_worker.py`](../stemsplit/lossless_worker.py) already separates a
  local source with `htdemucs_6s`, accepts an explicit `device`, and writes the
  six canonical lossless stems. Its automatic choice is CUDA or CPU; it does
  not select Apple's GPU. The local handler currently does not expose that
  device argument.
- [`lossless_handler.run_local`](../stemsplit/lossless_handler.py) already
  produces a local package, including the final cleaned `handoff.json`.
- [`lossless_intake.py`](../library/src/shizzle_server/publish/lossless_intake.py)
  separates verification and local delivery conversion from S3 publication and
  catalog activation. The proof can call `load_and_verify_package()` and
  `transform()` without publishing anything. Its full CLI also publishes, so
  the proof must use those local functions rather than invoke that CLI.
- [`AddSourceModal.tsx`](../player/src/components/source/AddSourceModal.tsx)
  already has file drop, metadata, submission, and job progress. Its submission
  currently calls `uploadFile`; link acquisition will be a second input path.
- [`ingest/`](../ingest/README.md) already supplies the Docker YouTube downloader.
  Its store still reports `archive_state = not_uploaded`: automatic S3 archive
  and processing integration are remaining implementation work.

## Execution arrangement

Use an isolated, project-local `uv` environment for the native separator. Keep
the established model and its original weights. PyTorch's
[MPS backend](https://docs.pytorch.org/docs/2.14/notes/mps.html) provides access
to Apple's GPU. Demucs upstream has
[MPS handling in its model](https://github.com/facebookresearch/demucs/blob/main/demucs/htdemucs.py),
including CPU work for part of the spectral path; GPU acceleration does not
mean every operation must run on the GPU.

Docker remains appropriate for download, queue, and delivery conversion. The
existing CUDA image cannot provide Apple GPU execution inside a normal Docker
Desktop Linux container; Docker documents general container GPU support for
[Windows/WSL2 with NVIDIA](https://docs.docker.com/desktop/features/gpu/).
The separator is the one native helper. For this proof, reuse the FFmpeg already
installed on the Mac to run the existing core with minimal adaptation. The
eventual container services exchange job files with that helper.

No global package installation is needed. New experiment dependencies are
PyTorch/TorchAudio for model execution, Demucs for the same trained separator,
and the existing audio/validation dependencies. Resolve compatible arm64
versions, pin them in an experiment lockfile, and record any differences from
the repository's CUDA image pins. Cache official model weights before timing
inference, record their hashes, and verify a subsequent model load needs no
download. Model conversion or a different separator is not the first experiment.

## Proof sequence

### 1. Reproducible local runner

Add a small harness under `evidence/spikes/mac-stem-separation/`. Reuse the
worker's extraction, separation, role mapping, WAV writer, and handoff builder.
Expose explicit `mps` and `cpu` choices; do not silently run the whole model on
CPU and call that a GPU result. Keep inference settings explicit and matched to
the existing worker, including segment length, overlap, shifts, and precision.

Write weights, media, and run reports under gitignored runtime directories.
Record source checksum, source range, dependency versions, code revision, model
weight hashes, device, inference settings, timings, and memory observations.
Use a new output directory per attempt; write the cleaned handoff last.

Pass: the real model loads, its selected device is verified, and a small tensor
operation plus a real model segment executes. A device-availability flag alone
does not satisfy this step.

### 2. Sixty seconds of real music

Use the already downloaded YouTube source `mvfFv6bc23o`. Select and record a
60-second music excerpt, initially 01:00–02:00, and retain the full original.
Make one synchronized source excerpt so its video and decoded audio have the
same zero point. Run MPS and a CPU reference on identical PCM, model weights,
settings, and random seed.

Produce vocals, drums, bass, guitar, piano, and shizzle. Independently verify
the JSON schema, hashes, actual WAV format, stereo channels, 44.1 kHz rate,
sample-zero start, and identical sample counts with the existing intake.
Compare per-stem levels, waveform differences, and alignment against the CPU
reference; prepare matched listening excerpts for vocals, accompaniment, and
the other individual stems. Floating-point differences between backends are
expected; identical output hashes are not a requirement. Nor must the six
estimated stems sum perfectly to the original recording.

Pass: a real six-stem package is accepted, outputs are finite, and there is no
unexplained missing stem, level change, alignment error, or audible regression
against the reference. Separation quality and package validity are reported
separately. Existing policy checks are not relaxed to make a benchmark pass.

### 3. Sustained processing and recovery

Run a representative five-minute excerpt, then a full song or the complete
download as a longer workload once measured speed permits. Report each input
duration accurately; an excerpt is not evidence of a completed full concert.

Measure cold setup separately from warm extraction, inference, WAV writing,
and delivery conversion. Report real-time factor = processing seconds / media
seconds, peak process memory, available MPS memory statistics, and system
memory pressure/swap observations. Synchronize MPS before stopping GPU timers.
Time individual stages and the entire job so conversion costs remain visible.

Repeat a warm run, cancel a run, and retry into a fresh attempt. Cancellation
must leave no completed handoff; the Mac should remain usable. Start with one
separation job at a time. Proposed performance target: a five-minute song in
five minutes or less is ideal; up to ten minutes is a useful initial result.
These are evaluation targets, not measured promises or a user-approved maximum.
If slower, report the measured cost rather than call local separation impossible.

If MPS fails, identify the actual failing operation and attempt a bounded
compatibility fix while preserving the model. A mixed CPU/GPU path is acceptable
if measured and useful. CPU provides a local functional baseline. Evaluate an
MLX/Core ML implementation of the same model only if evidence justifies that
additional work; RunPod remains available without changing the front end again.

### 4. Prove the existing deliverable

Feed the accepted local package and synchronized source video into the existing
`load_and_verify_package()` and `transform()`. This must produce the normal six
M4As, silent MP4, and manifest under `shizzle-browser-v1`, using the existing
gain, alignment, full-decode, and size/bitrate gates. Save the returned manifest
after the complete candidate succeeds.

Load that newly generated candidate through a local test fixture for the
existing web player and the native player. Check stem selection and a few seek
points specifically on these new outputs. This is the final output check for
separation, not a continuation of unrelated player feature work.

Pass: locally generated stems survive the unchanged delivery pipeline and play
in both consumers without a Mac-specific file format. The initial proof is
local and requires no RunPod job or shared-library mutation.

## Wiring after the proof

```mermaid
flowchart TD
    UI["Existing front end: drop file or paste link"] --> Acquire["Mac downloader / local file"]
    Acquire --> Archive["Archive original in S3 and verify"]
    Archive --> Process["User requests processing"]
    Process --> Local["Mac native six-stem worker"]
    Process -. "User chooses cloud" .-> Cloud["Existing RunPod worker"]
    Local --> Package["Same lossless-stem-v1 package"]
    Cloud --> Package
    Package --> Delivery["Existing delivery conversion and audits"]
    Delivery --> Publish["S3 publication + existing catalog activation"]
    Publish --> Library["One shared library on every device"]
```

Reuse the React source in `player/` for the local app rather than maintain a
second set of screens. Add a local backend adapter to `player/src/lib/api.ts`
and link handling to the existing source dialog. Keep download/archive progress
distinct from processing and playable-library readiness.

Add a local-worker provider at the existing job dispatch boundary. The cloud
API still allocates identity/generation and records the selected attempt; the
Mac claims work, reports progress, and submits the completed package. Carry
over the existing lease, retry, immutable attempt, and completion checks.
Provider-neutral job state must not require invented RunPod job IDs for Mac
jobs. The existing RunPod provider remains intact.

The first integrated slice can send the Mac-produced lossless package through
the existing server delivery/publisher. Move that same delivery transform into
the local container afterward if desired; it does not require another UI or
media-format rewrite. Direct S3 uploads still need validated publication and
catalog activation through the existing service. A file sitting in S3 alone is
not a visible library entry.

Preserve invariants A1–A7/A10 for package identity and completion, C1–C7 for
publication, D1–D7 for delivery, and F3 for the single schema writer. Before
production integration, specify the native helper's immutable code/environment/
weights identity in the existing provenance contract without pretending it is a
CUDA image, and document the native equivalent of A9's offline-weight guarantee.
Any contract change includes its specification and guarding test.

Integration acceptance is one URL → download → verified S3 original → explicit
processing → local six stems → normal delivery → shared library entry visible
from both the Mac and website. Also verify that an archived source survives
the Mac stopping, can be retrieved on another device, and can be explicitly
sent to RunPod. A paid fallback test is a separate chosen processing action.

## Deliverables and decision

Retain the runner, lockfile, reproduction instructions, and a dated result
report with exact input ranges, stage timings, memory measurements, output
validation, and listening status. Media and model weights remain gitignored.
Run the affected worker/intake tests when adding the harness or device adapter;
run the existing player checks when its adapter is implemented.

The decision is whether this Mac can produce the shared package at acceptable
quality, speed, and memory use. If yes, integrate the local provider and reuse
the front end. If the package is valid but processing is slow, choose local or
RunPod per job using the same input dialog and shared library.
