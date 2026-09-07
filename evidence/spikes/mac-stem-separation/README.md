# Mac six-stem proof: separation passed; playback acceptance pending

Run on 2026-09-06 local / 2026-09-07 UTC, M4 Pro Mac mini, 24 GB unified
memory, macOS 26.6.2. These are real model runs against downloaded YouTube
media, not copied stems or a synthetic fixture.

| Input | Audio duration | Separation | Extract/load/separate/write/verify |
|---|---:|---:|---:|
| Roth / Sheehan / Vai / Bissonette, excerpt 01:00–02:00 (`mvfFv6bc23o`) | 60.000 s | 11.026 s | 11.547 s |
| Galactic Empire — The Imperial March, entire download (`nohQReM7BpI`) | 255.861 s | 18.219 s | 19.926 s |

The model was explicitly on `mps:0`, Apple's GPU. No silent whole-model CPU
fallback was enabled. Demucs itself uses the CPU for portions of spectral
processing. The second run benefited from prior GPU kernel warmup. Timings
exclude environment setup, the initial weight download, Python imports, and
final provenance/report serialization; they are local processing measurements,
not URL-to-shared-library times.

Both runs emitted **vocals, drums, bass, guitar, piano, shizzle**, each stereo
44.1 kHz float32 WAV. The 60-second output has 2,646,000 frames in every stem.
Each package passed the existing `lossless-stem-v1` JSON schema; every output
was fully read back, checked for finite samples, verified to preserve the
separator's float samples without normalization/clipping, and checked for
matching frame counts, byte sizes, and SHA-256. The repository's existing
`write_stems()` and `build_handoff()` create the package. Handoff is written
after the checks, with a clearly identified local-proof runtime provenance.

This proves local model execution and a structurally valid lossless package.
The user confirmed that the complete Star Wars download is the intended
end-to-end test track; the Roth excerpt was only the initial hardware check.
Listening quality and CPU-versus-MPS equivalence remain unverified. Neither
run contacted RunPod or uploaded media.

### Whole Star Wars song: existing delivery pipeline and listening setup

The complete Star Wars package also passed the existing
`lossless_intake.load_and_verify_package()` validator, including independent
hash and ffprobe checks. The unmodified `transform()` then generated all six
M4As, silent MP4, and normal browser manifest locally. All seven delivery
artifacts passed the existing profile audit and full decoding checks.

Delivery conversion/auditing took **50.486 seconds**, separate from the
19.926-second separation/extraction/write check above. The converter's existing
bounded video retry reduced the generation from 2.564 to **2.360 Mb/s**.
Final media totals **75,475,117 bytes**; the measured common manifest trim is
**-4.4 dB**, applied equally to all stems by the player. No policy gate was
changed or bypassed.

The candidate is retained at
`~/Library/Application Support/Shizzle/player/proofs/imperial-march-local-mps/`.
The native player visibly loaded its full **4:16** timeline and all six local
stems. It is paused at zero for the user's listening check, with Harbinger
selected, video on LG, and the mixer on Dell. The player was opened only to
present this new output; unrelated player development/testing remains paused.

`output/mac-stem-separation/imperial-march-full-mps/delivery-report.json` records
the conversion result. Library dependencies came from its existing lockfile
into `library/.venv`; only local verification/conversion functions were called.
S3 publication and activation in the shared catalog remain unperformed.

## Acceptance handoff, 2026-09-07

Continue with [the one-song handoff](../../../docs/mac-one-song-acceptance-handoff.md),
which limits the next task to this complete Star Wars candidate and the existing
test procedure on web and Mac. Do not repeat the earlier library campaign.

The existing repository audio-quality calculation was applied to all six local
delivery stems using `audit_audio.py`. At the manifest's common -4.4 dB trim,
the web's -3 dB master headroom gives **-3.5 dBTP**, passing the -1 dBTP
pre-limiter ceiling. The native prototype currently omits that fixed headroom;
the equivalent FFmpeg mix at unity master measured **-0.5 dBTP**, failing that
ceiling, with no sample clipping or non-finite samples. These are decoded-file
calculations, not measurements captured from either running player's output.
The 35% listening volume does not establish acceptance at unity master.
No gain-policy fix has been made. Preserve this finding in the next test report.

Prior scoped tests passed: 56 stemsplit tests and 36 library tests covering
lossless intake, delivery profile, media audit, and audio quality. They are
component checks, not a completed Star Wars end-to-end result. The native
three-seek probe and 18 mixer/protocol/integrity checks are also only partial
coverage; prescribed full-duration playback and live browser acceptance remain.

The tracked [result snapshot](imperial-march-results.json) preserves source and
output identities, measurements, and this incomplete status without media or
credentials. Original runtime reports remain in the paths below. An import-only
lint cleanup followed the measured runs; their original runner hashes remain in
the retained handoff provenance and snapshot.

## Reproduce

The isolated `uv` project uses existing Python 3.11 and FFmpeg. It pins
Demucs 4.0.1, PyTorch/TorchAudio 2.8.0, NumPy 1.26.4, and SoundFile 0.14.0;
all transitive dependencies are recorded in `uv.lock`. No system Python
packages were installed. The PyTorch version differs from the CUDA image.

Demucs 4.0.1 does not contain the newer `demucs.api.Separator` entry point
referenced by `lossless_worker.separate()`. This proof uses its `apply_model`
API and the same float-preserving normalization approach already used in
`stemsplit/audio_processing.py`. Production worker code is unchanged. Settings
are one shift, 7-second segments, 25% overlap, float32, one job at a time,
and seed zero. These settings are recorded in each report.

From the repository root:

```sh
uv sync --project evidence/spikes/mac-stem-separation --locked --python 3.11
uv run --project evidence/spikes/mac-stem-separation --locked python \
  evidence/spikes/mac-stem-separation/prove.py \
  '/path/to/source.mp4' output/mac-stem-separation/new-run \
  --start 60 --seconds 60 --device mps
```

Omit `--start` and `--seconds` for the entire source. Use a fresh output
directory each time; the harness refuses to overwrite an existing attempt.
The source input for handoff is the exact extracted `input.wav`; the report
also records the original source path/hash and selected time range. Local
proof IDs and `local/input.wav` are not production catalog identities.

The official model checkpoint is cached beneath
`output/mac-stem-separation/torch/checkpoints/`:

```text
5c90dfd2-34c22ccb.th
sha256: 34c22ccb381c6f9fdbf324f04e1e2fe21aaaf293f5ded163a162697ff9a02ddd
```

The model was fetched from Demucs' configured Meta download host and reused
on both measured runs. This is cache-reuse evidence, not a network-disabled
load test. The original weight file is about 52.4 MiB and stays gitignored.

## Retained outputs

Runtime media, model weights, and machine-readable reports are gitignored:

- `output/mac-stem-separation/roth-60s-mps-2/`
- `output/mac-stem-separation/imperial-march-full-mps/`

Each contains `input.wav`, six files under `stems/`, `handoff.json`, and
`report.json`. The report records device, model/weight identity, dependency
versions, settings, timings, peak process RSS, and end-of-run MPS allocations.
RSS and GPU allocations are different measurements of unified memory; do not
sum them or describe end-of-run MPS allocation as peak GPU use.

An earlier `roth-60s-mps/` attempt stopped at the harness's overly strict
`mps` versus `mps:0` string comparison, before inference. Comparing the device
type fixed that assertion; the failed attempt has no completed handoff.

Retained source checks: the harness parses, and the scoped diff passes
`git diff --check`. No production code, cloud settings, or existing player
changes were altered by this proof.
