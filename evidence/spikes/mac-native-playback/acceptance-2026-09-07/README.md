# Native app checkpoint — 2026-09-07

The user authorized native player and UI changes around the unchanged Imperial
March package after confirming that it played correctly at the other end.
This snapshot preserves the current development evidence for returning to UI
review. It is **not a declaration of complete acceptance**.

Read the [native player guide](../../../../docs/mac-native-player.md) and
[full prescribed procedure](../../../../docs/TESTING.md#live-browser-playback-continuous-play-and-scrubbing)
before continuing. Only Star Wars media may be tested; other library entries
were browsed as metadata but their media was not loaded or played.

## Verified

| Check | Result | Evidence |
|---|---|---|
| Swift build | Passed | [Source and binary hashes](build-identity.json) match the checked build. |
| Source/package/media unchanged | 15/15 hashes and sizes match | [Identity](identity-after.json); specifications unchanged. |
| Mixer, protocol, integrity and near-end replay | 27 checks passed | Existing `--checks` command; actual AVAudioMix gains, trim/headroom, remote controls, Reset, startup and replay. Final local log: `output/one-song-acceptance/2026-09-07/native-studio/player-checks-final.log`. |
| Keyboard and UI handlers | 36 checks passed | [Complete ledger](ui-checks.json): hidden responder tests, all six number keys, levels, mute/solo, text-input exclusions, loading guards, stale catalog notices and Return selection callback. |
| Playing seeks | 20/20 passed | [Transport observations](native-transport-acceptance.json), seed 1511464998. Maximum callback settlement 0.2409 s; total fresh advancement observation 0.5589 s; all below 3 s. |
| Pause/resume | 12/12 passed | Same report: maximum paused drift 0.700 ms; minimum resumed advancement 0.687 s. |
| Full natural end and replay | Passed | Full 255.860680272-s track; actual end notification observed; replay through `session.play()` advanced to 0.1076 s within its 3-s observation. Explicit restart advanced to 0.4301 s. |
| Decoded video frames vs player clock | Sampled bound passed | 29 actual frames, maximum difference 33.263 ms, below 50 ms. Physical audio/video latency is not measured. Runner video mapping fields are declared values, not actual mapping readback. |
| Unity-master full-song Apple mix render | Passed | [Audio quality](native-render-quality.json): -3.7 dBTP against -1 dBTP ceiling; zero NaN/Inf and no sample clipping, all 11,283,456 frames. Offline output, not hardware capture. |
| Real keyboard UI | Observed working | Number focus, level arrows, M/Space mute, S solo, Tab between faders, Command-0 Reset, Command-P transport, text search, Select All and library arrows exercised through Computer Use. |
| Shared catalog and workflow | Live reads passed | Native UI and production API showed 27 catalog entries, one job and six events. Workflow update timestamps advanced across polls. Counts describe that observation, not a permanent catalog total. |

The original native mix measured -0.7 dBTP and replay stayed at the endpoint.
The player now applies fixed -3 dB output headroom while retaining manifest
trim, and successfully rewinds before replay. No media was reprocessed. No
new limiter or exact browser-DSP equivalence is claimed.

## Remaining when we return

1. Review the native interface with the user. The app is built locally at
   `output/mac-native-playback/Shizzle Native Check.app`, window name **Shizzle**.
2. Complete updated-player listening: default mix, each solo, vocals mute,
   loud passages, master silence/restoration and playing drags. The user asked
   for time before listening; do not infer this result from muted tests.
3. Verify detached LG video/Dell controls and physical Harbinger routing/sync,
   plus a fresh physical tablet remote pass. Selections and connection status
   were observed; full updated-player acceptance of those paths remains open.
4. Retain the user's confirmation of web playback as user-provided evidence.
   No new production stress/natural/faults campaign was executed in this change.
   The proposed S3 drop-box contribution service is web-side work, not a native
   upload implementation. The current Mac session uses the preserved local proof.
5. Same-page replacement using another track remains excluded by the user's
   explicit scope. Do not call that test passed.

The snapshot contains test results only. App binaries, raw PCM renders, media,
and local one-off measurement executables remain in ignored `output/`. The
committed `--checks` / `--ui-checks` and written full procedure are the test
entry points; passing either command alone is not complete acceptance.
