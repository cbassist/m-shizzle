# [Library] — Import completed Mac media — No client-accessible registration path

**Upstream issue:** https://github.com/mdc159/shizzle/issues/45

**Reporter:** Codex, on behalf of the project owner  
**Date:** 2026-09-07  
**Severity:** Medium — blocks acceptance and contribution of locally processed media  
**Reproducibility:** Confirmed in the inspected upstream API and publication code

## Summary

A Mac client with working Shizzle AWS/S3 access and a completed, separated and browser-ready media package has no supported application operation to contribute that package to the shared library. Existing publication and registration functions are available internally, but the client cannot complete the workflow through the production API without operational access to the server/database.

The requested capability is a repeatable, programmatic import of already-processed media. The shared web catalog must remain authoritative; the Mac's local catalog is a refreshed cache of that catalog, with media cached locally for native playback.

## Expected Behavior

An authorized client can contribute exactly one completed `shizzle-browser-v1` candidate to S3, request validation/publication/registration, and receive the canonical track ID and active generation. That track then appears through `/api/library`, and `/api/tracks/{id}/manifest` supplies the normal signed CloudFront media URLs backed by private S3. Refreshing the Mac catalog shows the same record.

Acceptance criteria:

- [ ] Provide a documented machine-callable import/finalization operation and a small client command; ordinary imports require neither VPS SSH nor database credentials on the Mac.
- [ ] Authenticate and authorize contribution explicitly, including when ordinary browsing is available without a passcode; deliver client credentials through the existing broker and keep them out of output/artifacts.
- [ ] Validate the actual uploaded bytes and manifest: six canonical stems plus silent video, hashes/sizes, complete decode, timeline/profile limits, and decoded default-mix safety. Preserve the Mac source/model/environment provenance accurately.
- [ ] Reuse existing publication and repository contracts: deterministic identity (C4), immutable generations (C1), manifest-last completion (C2), format guards (C3), and registration only after a complete validated candidate (C6–C7).
- [ ] Retries after interrupted upload, publication, or registration converge on one record; mismatches fail without overwriting an existing generation, moving another generation's pointer, or resurrecting a deleted track (C5).
- [ ] Preserve the finished media bytes: no new separation job, re-download of the source video, or unnecessary re-encoding.
- [ ] Return a clear result/status usable by automation and expose the canonical ID/generation through the existing library API; refreshing the Mac cache must not create a separate authoritative catalog.
- [ ] Add focused API/publication tests and applicable PostgreSQL contract checks for authorization, invalid/incomplete candidates, interrupted retries, conflicts, and successful registration.
- [ ] Validate the new Imperial March generation through production web playback using the existing `stress`, `natural`, and `faults` harness modes with its explicit ID, seed `1511464998`, repeat count `1`, and separate redacted reports; supplement missing UI coverage from `docs/TESTING.md`.
- [ ] Restrict live acceptance to this new Star Wars track. Do not select, modify, reprocess, or rerun acceptance on any other library song. Native acceptance uses the corresponding local media; report both consumers' actual results and stop.

## Actual Behavior

- The upstream API exposes source upload and URL-submission operations but no completed-package import/finalization operation.
- `GET /api/library` reads `TrackRepository.list_tracks()`. Media stored in S3 is not itself a catalog record.
- `lossless_intake.stage()`, `Publisher.publish()`, and `lossless_intake.activate()` already separate staging, publication, and database registration internally.
- The existing intake CLI always calls `transform()` before staging, so invoking it to import this retained browser-ready candidate would repeat conversion.
- Live production preflight found no matching Imperial March entry. AWS access to the Shizzle bucket succeeded. No S3 upload, database registration, or production change was performed during this investigation.

## Reproduction Steps

**Prerequisites:** Existing Shizzle S3 access and one completed local `shizzle-browser-v1` package with six M4As, audio-less video, and a valid manifest. The motivating package is Galactic Empire — Star Wars — The Imperial March, source video `nohQReM7BpI`, duration `255.860680272` seconds, processed on an M4 Pro Mac mini. A fresh checkout does not contain these gitignored runtime media files.

1. Inspect upstream `master` at `3fe9d78576f0af4882678eee0aec40adb570ff46` and the API route declarations in `library/src/shizzle_server/api/routes.py`.
2. Look for a supported request to register/publish an already-separated and converted package. The exposed `/api/upload` accepts source video and creates a processing job; it does not import finished media.
3. Inspect `lossless_intake.stage()`, `activate()`, and `main()`: registration is an internal database operation, while `main()` unconditionally calls `transform()`.
4. Open the production library and look for the new candidate. The observed preflight has no match; there is no exposed completed-package operation with which the Mac can finish this contribution.

### Minimal Reproduction

This is a missing supported workflow, not a failed S3 PUT. The evidence is the API/function boundary above plus the production preflight below. Do not upload a source video or select an existing library song as a substitute reproduction.

## Environment

### Toolkit & Agent

| Detail | Value |
|---|---|
| Upstream repository/revision | `mdc159/shizzle`, `master`, `3fe9d78576f0af4882678eee0aec40adb570ff46` |
| Mac fork/revision | `cbassist/m-shizzle`, `codex/mac-youtube-ingest`, `51d88bf44ad774a0e4596afdd4aeb34248a6faa3` |
| Client | Codex desktop; terminal and Computer Use available |
| SATK/MATLAB | Not involved |

### Skills

`filing-bug-reports` was described and invoked for this report. Skill loading is not implicated in the application/API limitation; unrelated agent skills are omitted.

### Skill Conflict Analysis

N/A — no relevant conflict among invoked skills.

### Platform

macOS 26.6.2, arm64; M4 Pro Mac mini with 24 GB unified memory. Playwright 1.58.2 with Chromium 145.0.7632.6. Production preflight observed web build `/assets/index-Cy9p9I_J.js`; this is distinct from the inspected upstream Git revision.

## Error Output

No application error is claimed: no supported import request was available to submit. Actual production-browser preflight output:

```json
{"time":"2026-09-07T10:15:03.013Z","browser":"145.0.7632.6","base_url":"https://shizzle.systems/","build":"/assets/index-Cy9p9I_J.js","library_http_status":200,"matching_tracks":[],"production_track_available":false,"playback_tests_started":false,"reason":"This candidate has no production catalog entry"}
```

## Visual Evidence

N/A — API/publication workflow gap; no screenshot is needed to reproduce it.

## Impact

Blocks automated contribution and production-web acceptance of Mac-processed media. An operational workaround is to invoke the existing publisher and database activation functions from an environment with appropriate server/database access. That is not currently a supported client import workflow.

## Related Files

Links below are pinned to the inspected upstream revision:

| File | Relevance |
|---|---|
| [API routes](https://github.com/mdc159/shizzle/blob/3fe9d78576f0af4882678eee0aec40adb570ff46/library/src/shizzle_server/api/routes.py#L206) | Source upload, library lookup, and manifest delivery |
| [Lossless intake](https://github.com/mdc159/shizzle/blob/3fe9d78576f0af4882678eee0aec40adb570ff46/library/src/shizzle_server/publish/lossless_intake.py#L489) | Existing stage/publish/activate building blocks; CLI repeats transform |
| [Publisher](https://github.com/mdc159/shizzle/blob/3fe9d78576f0af4882678eee0aec40adb570ff46/library/src/shizzle_server/publish/publisher.py) | Immutable publication and staged-object verification |
| [Repository](https://github.com/mdc159/shizzle/blob/3fe9d78576f0af4882678eee0aec40adb570ff46/library/src/shizzle_server/db/repository.py) | `track_id_for_import`, `upsert_imported`, generation conflicts/activation |
| [Testing](https://github.com/mdc159/shizzle/blob/3fe9d78576f0af4882678eee0aec40adb570ff46/docs/TESTING.md) | Prescribed production playback and media acceptance |
| [Mac one-song handoff in fork](https://github.com/cbassist/m-shizzle/blob/51d88bf44ad774a0e4596afdd4aeb34248a6faa3/docs/mac-one-song-acceptance-handoff.md) | Retained candidate identity, provenance, evidence, and scope |

## Notes

One possible implementation for evaluation is a protected finalize operation: the Mac uploads a completed candidate to S3 staging, then the server reuses its validators, immutable publisher, and repository registration functions. Endpoint shape and execution model remain design decisions; this issue specifies the observable contribution behavior rather than a required implementation.

Any server change should follow the repository's normal review and gated deployment process. This issue does not authorize unrelated library mutations or fold native playback defects into the import implementation.
