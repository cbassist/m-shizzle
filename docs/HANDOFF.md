The [shared-library contribution implementation](shared-library.md) adds completed-media
intake and automatic Mac publication behind a server rollout flag. Selected Mac
songs are retained locally; metadata-only changes update the saved manifest.
Production deployment and live Imperial March publication/playback acceptance
remain pending; see the dated implementation evidence linked from that guide.

# Current handoff

The Mac work now includes the [video-first native player, local import dialog, and iPad remote](mac-native-player.md).
The latest [stage redesign checkpoint](../evidence/spikes/mac-native-playback/STAGE-RESULTS.md)
records this build and the remaining shared-publication boundary.
The user confirmed Star Wars playback at the other end and authorized player
changes around the unchanged package and specifications. The shared catalog
remains authoritative; native media is cached from published delivery URLs.

The [2026-09-07 native checkpoint](../evidence/spikes/mac-native-playback/acceptance-2026-09-07/README.md)
records the results and remaining UI/listening/display checks. Resume there.

For the retained acceptance history on `codex/mac-youtube-ingest`, see the
[one-song acceptance handoff](mac-one-song-acceptance-handoff.md). The complete
Star Wars song is already downloaded, locally separated, and converted into
the shared delivery format. The prescribed acceptance checklist remains required; native command checks
alone are not completion. Dated baseline and updated-player evidence are retained.

Use the [README](../README.md) for the application overview and
[Setup](SETUP.md) to bring up the API, player, or cloud pipeline.

The code implements upload, S3 source transfer, RunPod submission and polling,
lossless verification, browser derivation, immutable publication, playback,
remote mixing, and the pipeline dashboard. URL acquisition remains a stub
that fails with `YTDLP_BLOCKED`.

The production URL is <https://shizzle.systems>. Endpoint pool size,
deployed digest, database contents, and prior acceptance runs are live facts,
not source-code guarantees. Confirm them using
[Deployment and rollback](AUTOMATION.md) and the
[RunPod runbook](../deploy/runpod/README.md).

The [current review](REVIEW.md) records the inspected revision, tests, live
browser observations and GitHub issues. Review those issues before deciding
on runtime changes.

- [Architecture](architecture.md): component and job/remote swim lanes.
- [Invariants](INVARIANTS.md): required contracts and guards.
- [Testing](TESTING.md): automated, stem optimization, browser stress and listening procedures.
- [Playback troubleshooting](playback-troubleshooting.md): diagnosis and evidence.
- [Lossless handoff](../interfaces/lossless-stem-v1/spec.md) and
  [browser delivery](../interfaces/shizzle-browser-v1/spec.md): format contracts.

Experiments under `evidence/` are retained for reproducibility. Their dated
results describe those runs, not current deployment status.
