# Video stage checkpoint — 2026-09-07

The built Mac prototype now uses the web player's video-first arrangement:
full-window aspect-fit video, left library and right mixer drawers, overlay
transport, full screen, shared job history, and a unified local source dialog.
The existing audio routing, separate display presentation, package verification,
published trim, keyboard commands, and remote protocol remain in use.

## Verified in this run

- `build.sh` completed with the installed Swift toolchain; the final app was
  opened and inspected through macOS accessibility and screenshots.
- **50 UI/responder checks passed**: existing keyboard/loading/catalog guards,
  stage bounds at 1220×850 and 960×700, six faders, edge reveal, keyboard pinning,
  removal of invisible focus, chrome visibility, file selection, switching from
  file to URL, canonical YouTube links, and rejection of unrelated hosts.
- **27 native playback/mixer/protocol/integrity checks passed**, including actual
  mixer gains, pause/replay, remote validation, and corrupt-cache rejection.
  Two initial runs hit timing assumptions in the existing test: first-start
  clock at a fixed 500 ms and the zero-time instant just after rewind. The test
  now waits within a bounded three-second deadline for actual clock advancement;
  its pass conditions still require both rewind and playback. Playback code and
  the retained acceptance media were not changed for this repair.
- **Four local-runner tests passed**: bounded copying, no overwrite of a retained
  source, failed source validation never reports readiness, and atomic receipts.
  Ruff and `git diff --check` passed.
- A real **Imperial March** import was submitted using the new YouTube field.
  The existing downloader returned its already-downloaded source, which was
  copied into a fresh import attempt. The Mac GPU separated six stems, and the
  existing intake validator/converter completed the media audit. The native UI
  reported local readiness, loaded the result, and retained its job across app
  restarts. This verified the acquisition-to-local-player path; it did not test
  a fresh uncached YouTube network download.
- The live web remote reported the loaded Imperial March title. A web mute
  appeared on the Mac; a native 0.5 fader appeared as −6.02 dB remotely; a remote
  −6.5 dB move appeared as 0.473151 on the Mac. Remote master zero also reached
  the Mac for silent full-screen video checks. The final reopened app restored
  its normal 35% master with unity faders and no mute/solo.
- Screenshots confirmed actual video frames, video-only full screen after the
  2.5-second idle delay, keyboard `1` restoring/focusing the mixer, and Escape
  closing it. The library, jobs, local queue, and QR remote guide were inspected.
  The mixer document was aligned to the top rather than the bottom of tall
  scroll views.

## Runtime evidence

Command reports remain gitignored under `output/mac-native-playback/`:
`stage-ui-checks.json`, `stage-player-checks-final.txt`, and the retained initial
failure reports `stage-player-checks.json` / `stage-player-checks-retry.txt`.

The new local attempt is
`~/Library/Application Support/Shizzle/imports/7053A089-CAF1-454E-A160-9B31072B2356/`.
It contains the durable `job.json`, copied source, processing log, verified
lossless package, and audited `delivery/manifest.json`. No previous acceptance
package was overwritten. These runtime files and media are not committed.

## Remaining acceptance and implementation

- **Shared publication is not implemented or deployed.** Production lacks the
  completed-package registration operation documented in
  [issue #45](../../../issues/BUG-001-completed-media-import-registration.md).
  The UI explicitly separates local readiness from shared availability. No S3,
  database, deployment, credential, security, or website change was made.
- Physical iPad Safari use, projector viewing, listening, and a full prescribed
  playback campaign remain unperformed in this redesign run. Desktop browser
  remote interaction is evidence for the relay, not physical tablet acceptance.
- The local importer is a repository-backed prototype, using the existing Mac
  Python environments, FFmpeg, cached model, and running loopback downloader.
  It is not a standalone installer. Dialog/app closure preserves a running job;
  a Mac reboot does not automatically resume incomplete GPU processing.
- Native faders still clamp positive remote dB to unity, as before. The existing
  shared relay has no per-player room selection.
