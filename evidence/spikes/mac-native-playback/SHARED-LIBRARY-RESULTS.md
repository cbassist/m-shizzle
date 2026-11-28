# Shared-library implementation checkpoint — 2026-09-07

Implementation checkpoint before PR creation. **Not deployed or enabled in production.**
The [shared-library guide](../../../docs/shared-library.md) contains both data-flow
Mermaid diagrams, physical storage locations, API contract and rollout procedure.

## Implemented behavior

- Authenticated completed-media creation, missing-object upload instructions,
  finalize and status endpoints; disabled until the server rollout flag is set.
- PostgreSQL contribution records, append-only events, worker leases/retries,
  server byte/decode/profile/default-mix validation, immutable publication and
  atomic catalog/ready registration. No separator or encoder in completed intake.
- Automatic Mac contribution for new completed jobs; interrupted upload resumes
  from its receipt. Historical jobs remain local unless explicitly opted in.
- Selected-only permanent media storage. Intelligent comparison updates local
  metadata without re-downloading unchanged files, including after app restart
  or access-link renewal. Repairs fetch only missing/corrupt files.
- Adoption of the Mac's own contribution without CloudFront media downloads.
- Visible library refresh in both clients, preserving search/selection/mix.

## Verification performed

| Verification | Observed result |
|---|---|
| Full library suite, excluding PostgreSQL | 435 passed; existing collection/deprecation warnings |
| Real PostgreSQL contract suite | 14 passed, including concurrent duplicate create/finalize/claim and expired lease fencing |
| Alembic 0006 downgrade and re-upgrade | Passed on isolated local PostgreSQL at port 5433 |
| Stemsplit suite and lint | 56 passed; lint passed |
| Ops metadata/migration tests | 28 passed |
| Player production build and lint | Passed |
| Browser library/manifest-trim regressions | 5 passed, including visible metadata refresh without media requests |
| Local import worker tests | 4 passed |
| Native build and `--library-checks` | Passed saved-copy, metadata reconciliation, selective repair, restart/retry and local-adoption checks |
| Existing native mixer/protocol/integrity checks | 27 passed against retained Imperial March candidate |
| Completed-media validator against real synthetic media | Full decoding and default-mix measurement passed without modifying files |
| Retained Imperial March candidate | Manifest validation, full decoding and default-mix quality passed; measured -3.5 dBTP with existing player headroom |
| Retained original/package/media identity readback | All 15 hashes/sizes match prior acceptance record |
| VPS deployment fault-injection tests | Passed in an isolated Linux container; macOS BSD sed cannot run this GNU-sed-based suite directly |
| RunPod deployment fault-injection tests | Passed on Mac |
| Whitespace and library lint | Passed |

Focused tests were rerun after final edits. Browser checks use a mocked local
control plane and may log expected proxy connection failures for unrelated
telemetry/remote routes. They are not production browser acceptance.

The Linux deployment test used the existing `shizzle-ingest:local` image with
network disabled, read-only root filesystem and disposable writable `/tmp`.
Tracked deployment files were piped in; no Docker Documents-folder permission
was changed. The test PostgreSQL service is isolated from the existing Honcho
PostgreSQL service and production.

## Remaining rollout and acceptance

- Repository review/PR convergence and human-approved deployment have not run.
  This checkpoint predates commit/push/PR creation. No production configuration
  or IAM change was made.
- Verify live server schema, FFmpeg availability and S3 intake-prefix grants,
  then enable contributions in API and orchestrator through controlled rollout.
- Publish only the retained Imperial March candidate and verify its canonical
  catalog ID/generation in both live clients. This has not been performed.
- Run the prescribed live browser stress/natural/fault checks and listening/UI/
  display acceptance in `docs/TESTING.md`. Command checks above do not replace
  those checks.

The built application is `output/mac-native-playback/Shizzle Native Check.app`.
Existing running playback was not interrupted or relaunched. Queue processing
continues while the app is open and resumes on the next launch; its existing
in-memory authentication may require Library sign-in after restarting.
