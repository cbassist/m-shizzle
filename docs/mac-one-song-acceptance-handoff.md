# Next task: accept one Mac-processed Star Wars song on web and Mac

Prepared 2026-09-07 on `codex/mac-youtube-ingest` in
`/Users/seabass/Documents/Projects/m-shizzle`. This handoff is included in the
checkpoint following `b14298c`; inspect the current Git revision on entry.

## User's goal and stopping point

The full Star Wars song is already downloaded, separated locally into six
stems, and assembled into the existing shared media format. Run the repository's
prescribed acceptance procedure on that same song in the web player and the
native Mac player, document what passes or fails, and stop for discussion.
Passing both establishes this portion of the Mac workflow and permits the next
phase: assembling the application. Do not start that integration in this task.

This is one-song validation, not another 27-track campaign. Do not substitute
the earlier Roth excerpt or an already-published song for the new output. Do
not redownload, reseparate, reencode, benchmark other models, or add features
without a concrete failure requiring it. If acceptance reveals a product bug,
report the precise failure and narrow proposed repair; do not silently turn a
tests-only task into an application rewrite. Routine per-file gates continue
for future songs; a full playback campaign is not required for every import.

## Exact input and completed work

The selected video is **Galactic Empire — Star Wars — The Imperial March**,
YouTube `nohQReM7BpI`, not a Metallica recording. Duration is **255.861 seconds**
(about 4:16). The earlier `mvfFv6bc23o` Roth/Sheehan/Vai download was the wrong
initial selection; its 60-second GPU check is historical only.

- Source MP4:
  `/Users/seabass/Library/Application Support/Shizzle/ingest/downloads/ca56f6df-f9c8-4b26-b219-cd93bd4a7a69/source.mp4`
- Source SHA-256:
  `27bc3bf689a39124e1b189c3498a566b02a5d4d9ceca4fe86594bb9e8210de71`
- Full lossless package and reports:
  `output/mac-stem-separation/imperial-march-full-mps/`
- Browser-format candidate manifest:
  `/Users/seabass/Library/Application Support/Shizzle/player/proofs/imperial-march-local-mps/manifest.json`
- Compiled native app:
  `output/mac-native-playback/Shizzle Native Check.app`

These paths are local runtime data, intentionally gitignored. A fresh clone
does not contain the media or model weights. Start the next task on this Mac's
existing checkout; verify the retained hashes before testing.

On this M4 Pro Mac mini (24 GB unified memory), `htdemucs_6s` ran explicitly on
`mps:0`: **18.219 seconds separating**, **19.926 seconds including extraction,
model load, writing, and verification**. All six float32 stereo 44.1 kHz WAVs
have 11,283,456 frames. The lossless schema, hashes, finite values, and exact
float write/readback checks passed. The repository's independent lossless
intake also accepted the package.

The unchanged `lossless_intake.transform()` produced six M4As, silent video,
and `shizzle-browser-v1` manifest in another **50.486 seconds**. All seven
media artifacts passed the existing profile audit and full decode. Total
media is **75,475,117 bytes**, and every stem has common `default_gain_db = -4.4`.
No RunPod job was used. No S3 upload or catalog activation was performed.

See [proof README](../evidence/spikes/mac-stem-separation/README.md) and
[tracked result snapshot](../evidence/spikes/mac-stem-separation/imperial-march-results.json).
Raw reports are `report.json`, `delivery-report.json`,
`decoded-audio-quality.json`, and `cloud-preflight.json` in the lossless output
directory. Historical timings are not a claim about a newly executed run.

## Known finding to retain, not hide

The prescribed decoded audio-quality calculation already found a mismatch:

| Default mix at unity user master | True peak | Existing -1 dBTP ceiling |
|---|---:|---|
| Web policy, including fixed -3 dB headroom | -3.5 dBTP | Pass |
| Native prototype policy, without fixed headroom | -0.5 dBTP | Fail |

Both calculations had zero non-finite samples and no sample clipping. This
uses the repository FFmpeg mix/quality helpers on the actual candidate files;
it is not a capture of live AVFoundation or browser output. Verify the native
rendered result during acceptance. The native app's initial 35% user volume
does not prove the unity-master case. No fix has been applied. A likely narrow
repair is preserving the shared trim and applying the same fixed master
headroom in the native mix; do not alter the media or weaken the ceiling.

Relevant code: `NativeSession.mix()` in
`evidence/spikes/mac-native-playback/NativePlayback.swift`,
`player/src/lib/playback/mediaElementEngine.ts`, and
`evidence/spikes/mac-stem-separation/audit_audio.py`.
The audit adapter currently hardcodes the two pre-fix policies: do not call
its native row a measurement of a future changed player.

## Prescribed acceptance, using the same candidate

Read [TESTING.md](TESTING.md), [INVARIANTS.md](INVARIANTS.md), and both interface
specifications before adapting any checks. Use
`player/e2e/playback/production-playback.spec.ts`; the old
`e2e/stem-split.spec.ts` is documented as stale and must not be blindly run.

1. Verify source/candidate identity. Record code/build, browser/version, time,
   track ID, generation, profile, and media hashes. Local proof UUID and
   `local/input.wav` are not production identities. Preserve actual native
   runner/environment/weight provenance; do not label it a CUDA image.
2. Web: run the existing `stress`, `natural`, and `faults` modes on exactly
   the Star Wars track. Set `SHIZZLE_TRACK_ID` explicitly: omitting it runs
   the entire returned library. Use seed `1511464998`, repeat count 1, and
   a different redacted result file for each mode.
3. Cover staged Blob video, six advancing stems, media errors, PCM, 20 seeded
   seeks, 12 button pause/resume cycles, mute/solo/faders/reset, master zero
   and restore, Space separately, full natural end, and replay. Supplement
   the harness where the written procedure is broader than its automation.
   Its `gainLinear` metric explicitly reports the user fader, excluding trim;
   the reset assertion near unity is therefore not a bug for this -4.4 dB track.
4. Native: exercise the equivalent transport/mixer/UI behaviors with these
   same files, including the entire 4:16 natural playthrough and replay.
   Native media shares one AVPlayer composition timeline; do not fabricate
   six independent browser clock measurements. Measure the actual native
   timing/output available and document how it maps to each requirement.
   Range/CDP faults concern web delivery; cached native playback has no media
   Range request. Document that distinction rather than inventing a pass.
5. Keep the documented settlement/recovery bound of 3 seconds and settled
   inter-stem/video offset bound of 50 ms; the browser helper uses 40 ms.
   Check same-page replacement/cleanup using one existing control track only
   if needed for that step, then return to Star Wars. This is not a second
   full acceptance run or a library campaign.
6. Record audible observations honestly. PCM and clocks are not proof of
   physical sound quality. Ask for a concise listening judgment where needed;
   do not claim to have heard Harbinger through a muted CLI probe.

The production harness environment and invocation are in `docs/TESTING.md`.
Use `SHIZZLE_E2E_BASE_URL=https://shizzle.systems`,
`SHIZZLE_PRODUCTION_PLAYBACK=1`, and `SHIZZLE_E2E_HEADLESS=1` along with the
explicit ID/mode/seed/result path. Supply any passcode through the approved
secret broker into the process environment; never write it to a command,
report, captured request, or repository file. `npm ci` already completed in
`player`; Chromium installation is not yet verified.

Existing native commands are partial checks, not the full acceptance suite:

```sh
bash evidence/spikes/mac-native-playback/build.sh
'output/mac-native-playback/Shizzle Native Check.app/Contents/MacOS/NativePlayback' \
  --checks '/Users/seabass/Library/Application Support/Shizzle/player/proofs/imperial-march-local-mps/manifest.json'
```

`--probe <manifest> <report>` fully decodes stems/video/mix, then performs only
three muted seeks with short advancement checks. `--probe-output` additionally
checks the selected device and preservation of the system default. Neither
tests full natural-end/replay or the Space UI path. Those paths are not yet
established in the native prototype; test them before declaring success.

Last observed UI: complete Star Wars candidate, paused at zero, Harbinger
selected for this app, master 35%, video on LG, controls on Dell. Recheck live
state before interacting. Command-2 focuses video; Escape or Command-1 returns
the preview. The remote mixer uses the existing website relay; avoid testing
two competing player sessions on that shared room inadvertently.

## Web test prerequisite and exact infrastructure

At 2026-09-07 06:58:03 UTC, the production library returned 27 tracks and no
matching Star Wars/Galactic Empire entry. Recheck this scoped fact. This new
candidate is not yet published, so production browser acceptance is pending.
Testing old cloud stems or a mocked API is not proof of this local generation.

The existing intake supports separate transform, stage, publish, and catalog
activation; see `library/src/shizzle_server/publish/lossless_intake.py`.
Arrange only the minimum existing publication setup for this one track if
available. S3 bytes alone do not create a library entry. Do not trigger a new
RunPod job, bypass the publisher with direct SQL, or invent a local-result
endpoint. If the missing publication path needs new application work, report
that prerequisite instead of expanding the tests-only scope. Preserve C4's
deterministic identity and immutable-generation rules.

- Documented VPS: **72.60.173.171**, `/opt/shizzle/prod`, compose `shizzle`.
  Source: `deploy/vps/README.md`.
- Web/API: **https://shizzle.systems**.
- CloudFront: **d2488k8kjndpsy.cloudfront.net**, **ELKN8VGSX0M64**.
- S3 bucket: **karaoke-pimpshizzle**. Source: `deploy/aws/README.md`.

SSH to the documented IP stopped at unknown-host-key verification. The prior
agent then tried the saved `fleet-kvm4` alias without proving it was this host;
the user questioned that detour and it was stopped. **Do not repeat the alias
guess or search unrelated fleet hosts.** Do not disable host-key verification.
Resolve access only for the documented destination through a verified route,
or state the precise missing prerequisite. No deployment or server change was
performed for this proof.

Ordinary AWS commands use the Mac's renewable default profile. Existing
broker entry points are `/Users/seabass/.local/bin/latchkey project shizzle --
command` and, only for production service credentials,
`shizzle-production-services`. Production DB hostnames are not automatically
local connections. Read local `AGENTS.md` credential guidance; do not copy
secrets or change security/credential settings. AWS access does not establish
VPS SSH access.

## What was checked and what the next report must say

Prior checks: 56 stemsplit tests passed, plus 36 library tests in
`test_lossless_intake.py`, `test_delivery_profile.py`, `test_media_audit.py`,
and `test_audio_quality.py`. The native 18-check command covers mixer/protocol
and integrity only. These component results do not establish this song's
completed end-to-end acceptance. Reuse valid results; rerun only checks
affected by a change, failed check, or unresolved concern.

Checkpoint verification on 2026-09-07: rebuilt the native app successfully and
reran its 18 checks against this Star Wars candidate (passed); checked the two
Python proof scripts with Ruff and the build script with Bash syntax checking
(passed); verified the source, six lossless stems, and seven delivery-media
hashes against the saved reports (all matched). The only proof-runner change
after those recorded separation timings was import formatting. No full-song
acceptance campaign was launched during the commit/handoff task.

End the next task with one concise pass/fail/pending table linked to evidence,
the exact source and published generation if available, any actual failure,
and a clear statement of whether both consumers passed. If both pass, document
the procedure as validated for this Mac path and stop. If something fails or
cannot be exercised, say exactly what and stop for discussion. Do not begin
frontend assembly, local queue/S3 automation, new model work, a PR/merge, or a
production deployment.

The checkpoint deliberately leaves a pre-existing credential-guidance edit in
`AGENTS.md` outside the commit. Do not discard or accidentally stage that edit.
Dependencies and large media remain local; production worker code, web player
code, infrastructure configuration, and repository invariants were unchanged
by the local proof.
