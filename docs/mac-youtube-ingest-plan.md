# Mac YouTube acquisition implementation plan

Status: local Docker acquisition and the local browser-extension files are
implemented; one real YouTube download and one real S3 native playback check
passed. Online inbox, automatic source archiving, and processing integration
remain proposed. See [local acquisition](../ingest/README.md) and
[native playback results](../evidence/spikes/mac-native-playback/RESULTS.md).
Source reviewed: `3fe9d78`.

## Agreed outcome

Share a YouTube link from a phone, iPad, or desktop, from anywhere. This Mac
downloads the video through a Docker worker and automatically archives the
downloaded source in S3. Once the server verifies the stored file, it waits there
until the user chooses **Process and add to library**. Processing can then run
without this Mac being online. The source remains available for downloading to
another device or processing later.

Uploading the source is automatic; starting stem separation is an explicit user
action. An archived source is distinct from a finished, playable library track.

The initial local stem-separation proof now passes on the Mac GPU; see
[measured results](../evidence/spikes/mac-stem-separation/README.md) and the
[integration roadmap](mac-stem-separation-proof-plan.md). Front-end and
processing integration remain to implement.
Shared-package compatibility has now passed the initial native check below;
listening acceptance remains open. Shared media stays on
`lossless-stem-v1` and `shizzle-browser-v1`.

## Recommended arrangement

```mermaid
flowchart TD
    Share["Phone Share action / browser button / pasted URL"] --> Inbox["Online link inbox"]
    Inbox -->|"Mac polls over HTTPS"| Download["Docker on this Mac: yt-dlp + FFmpeg"]
    Download --> Archive["Automatically upload source to S3 and verify"]
    Archive --> Wait["Stored in S3: waiting for user"]
    Wait --> Approve["User selects Process from any device"]
    Approve --> Pipeline["Existing RunPod / publication pipeline"]
    Pipeline --> Ready["Ready in shared library"]
```

The inbox stores links, routing, and progress. YouTube media acquisition happens
on the Mac's network connection. The worker makes outbound connections; the
phone does not need a direct connection to the Mac. A link can be accepted while
the Mac is asleep and downloaded when Docker and the Mac become available.
No Tailscale or home router configuration is required for this design.

Use a small addition to the existing cloud API for the inbox. This requires a
reviewed server deployment, but the first local download milestone does not.
Server deployment access has not been verified in this planning pass.

## Tools and connection details

Software installation and service credentials are separate setup steps. The
following was checked on this Mac on 2026-09-06:

| Component | Software status | Connection details needed |
|---|---|---|
| S3 inspection and download | Official AWS CLI v2.36.40 installed for this user; direct S3 retrieval verified through Latchkey | Existing Latchkey project binding; bucket name and actual AWS region |
| Docker acquisition worker | Docker 29.7.2; local arm64 image built and real concert download verified | No cloud credentials needed for this local slice; online inbox/archive connection follows |
| RunPod fallback | Existing `HttpRunPodClient` uses HTTPS via the project's `httpx` dependency; no RunPod CLI dependency | `RUNPOD_API_KEY` and `RUNPOD_ENDPOINT_ID` on the service that dispatches jobs |
| Native playback check | Swift 6.3.3; real S3 package fully decoded and native transport/UI exercised | Local package downloaded; playback itself needs no cloud credentials |

The AWS installer package was downloaded from AWS and verified as Amazon-signed
and Apple-notarized. The installation is at
`/Users/seabass/.local/share/aws-cli`, with commands in the existing
`/Users/seabass/.local/bin` path. No shell profile changes were needed. Follow the
current AGENTS.md Latchkey command wrapper; direct S3 reads now work through it.
Do not copy credentials into the repository or this downloader's configuration.

RunPod offers the optional [`runpodctl` management CLI](https://docs.runpod.io/runpodctl/overview),
but this code submits and polls jobs through its API directly. In the proposed
flow, the cloud orchestrator keeps RunPod credentials; this Mac does not need
them for acquisition or the S3 playback test. The RunPod worker also needs its
existing S3 source/output access. Check that endpoint configuration when testing
the fallback rather than creating another endpoint automatically.

## 0. Verify a real published package on this Mac

Before going beyond acquisition, retrieve one published generation
directly from S3: original manifest, video, and six M4As. Preserve its bytes and
verify available integrity hashes. Exercise full native decoding, a synchronized
native composition, seeking, and individual stem controls. Listen to the real
track on this Mac. The [native playback experiment](../evidence/spikes/mac-native-playback/README.md)
provides the test harness; a synthetic fixture does not satisfy this gate.

**Done:** the actual shared-library package plays locally through Apple's native
frameworks without changing its files, with listening and transport checks
recorded. Until then, do not treat shared-package native playback as proven.

Current result: a real published generation has passed full native decoding,
mixing, transport and UI checks. The native window is available for listening;
human listening quality and a full-duration real-time drift run remain open.

## 1. Prove local downloading in Docker

Create a separate acquisition worker under `ingest/`, with its own `uv` project,
lockfile, Dockerfile, and Compose definition. Start with a native `linux/arm64`
image for this Mac; structure it so a later `linux/amd64` build can run on a PC.
Docker client/server `29.7.2` is working on this machine. The local image has been
built and tested with the user's complete 30:34 concert.

Package the runtime in the image:

| Component | Purpose |
|---|---|
| Python and yt-dlp | Download and inspect the requested YouTube video |
| yt-dlp-ejs and Deno | Provide the JavaScript support documented for full YouTube extraction |
| FFmpeg and ffprobe | Merge/remux streams into a real MP4 and inspect the result |
| HTTP client and SQLite support | Archive downloaded files and keep durable local worker state |

Pin the runtime and dependencies; update yt-dlp by rebuilding the image. Install
nothing globally on the Mac. Use a host-mounted download directory and persistent
worker state so container recreation does not remove acquired files.

For the first run, pass one public YouTube URL to the container. Normalize watch,
short, mobile, music, and Shorts links to a video ID. Download only that video,
even if its URL includes a playlist. Preserve the full song, including its intro;
do not introduce automatic cuts or audio processing.

Select good-quality source streams and produce MP4 using yt-dlp's documented MP4
preset as the initial policy. This is a source acquisition choice, not the final
browser delivery profile. Prefer remuxing existing streams; only transcode if
the acquired streams cannot form the required source file. Validate the actual
container, presence of audio/video, readable duration, and the 2 GiB source size
limit. Record compatibility with the existing web uploader's 30-minute limit
separately; do not discard a longer acquisition solely for exceeding it. Keep
the finished file, checksum, canonical video ID,
title/artist suggestions, duration, and tool versions.

Start with ordinary public downloading. Also support an optional user-imported
YouTube cookie file kept only on this Mac. Mount the import read-only and copy it
into private writable container scratch space when yt-dlp needs to update its
cookie jar. Browser session connection/import is an explicit user action; never
put cookies in an image, repository, cloud inbox, or logs. The sharing tool only
sends the link. Automatic extraction from a Mac browser is not needed for the
first proof.

**Done:** one actual YouTube video is downloaded inside Docker, passes inspection,
plays locally as a source video, and survives recreating the container. No upload
or RunPod job is started.

## 2. Add the inbox, automatic S3 archive, and review queue

Add acquisition records separately from processing jobs. Sharing a URL must not
create a pending processing job: the current `/api/submit-url` feeds a downloader
stub and `/api/upload` immediately creates work for the cloud orchestrator.

Proposed cloud API:

| Endpoint | Responsibility |
|---|---|
| `POST /api/acquisitions` | Accept a link, assign a stable request ID, and target this Mac |
| `GET /api/acquisitions` | Show queue, download status, and any linked processing job |
| `POST /api/acquisitions/claim` | Worker claims one acquisition, including its automatic source upload |
| `POST /api/acquisitions/{id}/progress` | Record progress/completion against the active claim |
| `POST /api/acquisitions/{id}/upload` | Begin or resume a source upload and obtain scoped upload URLs |
| `POST /api/acquisitions/{id}/upload/complete` | Complete the upload and verify the stored source before marking it archived |
| `GET /api/acquisitions/{id}/source` | Authorize downloading the archived source using a short-lived S3 URL |
| `POST /api/acquisitions/{id}/process` | Create or return the linked processing job for an archived source |
| `POST /api/acquisitions/{id}/retry` | Retry a failed acquisition without creating a second request |

The server owns request IDs, routing, processing approval, and the durable source
receipt: S3 object reference, size, SHA-256, canonical video ID, and useful source
metadata. The worker's local SQLite state owns local paths, partial/finished
files, and upload progress. Local completion advances directly to uploading.
The inbox displays **Stored in S3 — ready to process** only after the server
verifies the stored bytes, size, and SHA-256. Do not treat a client-reported
completion or checksum metadata alone as verification. Acquisitions never appear
as playable tracks until the existing publisher creates a real library entry.

Use resumable S3 multipart uploads with server-issued, restricted presigned URLs.
Persist the upload ID and completed parts so an interruption resumes the same
upload. Give each upload attempt its own object key, for example
`sources/acquisitions/<acquisition-id>/<attempt-id>/source.mp4`, and bind the
verified object to the acquisition transactionally. A stale worker must not
overwrite a completed archive. The Mac receives application authorization and
scoped upload URLs; it needs no AWS or RunPod credentials. See the
[S3 multipart upload](https://docs.aws.amazon.com/AmazonS3/latest/userguide/mpuoverview.html)
and [presigned URL](https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-presigned-url.html)
documentation for the transfer mechanism.

Keep the archived source independently of temporary processing directories and
jobs. Source retention is explicit; finishing a job or clearing the Mac's cache
must not delete it. The source-download endpoint uses the verified server-side
object reference, never an arbitrary client-supplied S3 key. Keep existing
CloudFront track grants limited to published tracks (E5).

Use one worker and one concurrent download initially. Persist a worker ID so the
same Mac resumes its requests. Claims expire for interrupted operations; a
completed download stays assigned to the device holding its file until the S3
archive is verified. After that, source retrieval and cloud processing no longer
depend on that device. Sharing the
same video again returns its existing queue entry by default. Additional worker
devices can later use the same protocol with explicit destination selection.

Add a simple `/downloads` page to the existing React interface with Paste link,
title/artist editing, status, Retry, **Download source**, and **Process and add to
library**. It is the
initial queue screen, usable on this Mac and mobile; a later native Mac window
can use the same API. The user-visible states are:

`Queued for Mac -> Downloading -> Uploading source -> Stored in S3, waiting for you -> Processing -> Ready`

Use the existing single-user authentication for the initial release and a
one-time connect flow for the worker and share clients. Worker IDs are routing
labels, not authentication. Do not embed credentials in shared installation
templates. General queue responses expose the canonical video ID and safe
metadata, not arbitrary raw submitted URLs or local file paths (E1–E2).

**Done:** a link submitted while the Mac is offline remains queued, downloads
when the worker returns, and automatically reaches a verified S3 archive without
triggering processing. Stop the worker and retrieve the source from another
device; its checksum must match. An interrupted upload resumes successfully.

## 3. Process an archived source without the Mac

When the user presses **Process and add to library** from any connected device,
the server creates a job referring to the verified archive. Perform approval and
job linkage in one transaction. Repeated requests return the same linked job ID;
they do not create another job or need the Mac to acknowledge anything.

Add an archive source type/reference to job intake. During source preparation,
copy the verified archive within S3 into the existing canonical job source key,
`sources/<track_id>/source.mp4`, and bind its checksum to the job. Reuse the
RunPod dispatch, handoff verification, and publication stages. The current cloud
publisher already fetches that source from S3 when its local file is absent; no
second YouTube download or upload from the Mac is required.

This uses a separate acquisition/archive intake because the current
`/api/upload` immediately creates a processing job. Ordinary drag-and-drop
uploads retain their existing behavior. Archiving a source and publishing a
playable track remain separate states in the UI.

Keep the local source as a cache, with explicit local removal in the first
release. S3 is the durable copy after verification. This also supports fetching
the same source later for optional local separation.

**Done:** archive a video, stop the Mac worker, then choose Process from another
device. The real cloud pipeline publishes a playable shared-library track.
Repeated processing requests for that acquisition return the same job. This
acceptance run requires the user's chosen source and explicit processing action.

## 4. Make sharing convenient

Ship an iPhone/iPad Shortcut named **Send to Shizzle** first. It accepts a URL or
shared text, extracts the YouTube link, posts it to the inbox, and confirms
**Queued for your Mac**. Configure it in the Share Sheet so it is available from
YouTube and Safari where those apps supply a shareable link. It sends no media
and starts acquisition and automatic source archiving, without starting stem
separation. Test it on the actual phone/iPad, including cellular
access, rather than treating a desktop simulation as proof.

Provide the `/downloads` Paste link form as a universal fallback. Add a small
desktop browser extension with a toolbar action and **Send to Shizzle** link/page
context menu, using the same inbox endpoint. Start with Chromium on Mac/PC;
Safari on iPhone/iPad is covered by the Shortcut. A Safari extension/native share
extension can follow if the Shortcut interaction is insufficient. No downloader
logic or cookie-export capability belongs in this link-sharing extension.

**Done:** Share from a phone away from home and send a link from a desktop browser;
both download through this Mac, reach S3 automatically, and wait for the user to
process them. The queue page can retrieve or process archived sources while the
Mac is offline.

## Code changes and checks

| Area | Intended implementation |
|---|---|
| `ingest/` | Worker package, yt-dlp adapter, durable state, upload client, Docker/Compose, focused tests |
| `library/src/shizzle_server/api/` | Acquisition endpoints, scoped source upload/download, verification, and explicit processing action |
| `library/src/shizzle_server/db/` | Acquisition records, claims, source receipts, upload attempts, and processing-job linkage |
| `library/src/shizzle_server/orchestrator/` | Archived-source preparation via S3 copy, retaining existing dispatch/publication |
| `library/alembic/versions/` | Next migration; library remains the single cloud schema writer |
| `player/src/pages/DownloadsPage.tsx`, `player/src/main.tsx`, API/types | Queue page using existing UI conventions |
| `integrations/shortcuts/`, `integrations/browser-extension/` | Share clients and connection instructions |
| `docs/` | Setup, runbook, and precise updates to affected invariants |

Test URL normalization, durable restart/resume, duplicate sharing, upload retry,
source verification, and processing requests returning the same linked job.
Verify that uploading alone creates no processing job, a stale claim cannot
replace an archived object, and source access is limited to authorized records.
Exercise acquisition claims, archive finalization, and job linkage against
disposable Postgres, then run the relevant existing library/player checks.
Use mocks for orchestration tests, but complete the real Docker download and
device-share acceptance steps before claiming those features work. Include the
end-to-end test with the Mac stopped after archiving; this is the acceptance test
for the durable handoff.

Preserve A1–A10, C1–C7, and the existing D-series media policy. Document the optional
gitignored local cookie mount explicitly in E3 with its guarding tests if that
feature is implemented; preserve the no-log/no-image/no-commit requirement.
No production configuration, credentials, or sharing settings change during
planning. Deployment follows the existing reviewed PR and environment-gate flow;
this plan does not authorize creating a branch, commit, PR, or deployment.

## Next capabilities

**Local playback:** first cache a complete published generation on disk, including
its manifest, video, and six M4As. Build native playback against that local package
with one coordinated audio timeline and video synchronization. Preserve manifest
gain behavior and remote mixing where useful. This removes network fetching from
the playback path once a track is cached; actual playback improvement is measured
on this machine. It does not require changing the shared files or adding local
separation first.

**Local separation:** first prove the existing `htdemucs_6s` model with native
PyTorch/MPS using the [current proof plan](mac-stem-separation-proof-plan.md),
then add it as a selectable processing provider. RunPod remains available.
User-exported, already-separated material gets
a separate import path that skips the separator. Both feed the existing shared
media contracts.

## Primary references

- [Current upload boundary](../ingest/README.md) and [cloud path](architecture.md).
- [yt-dlp runtime dependencies](https://github.com/yt-dlp/yt-dlp#dependencies).
- [yt-dlp format selection and presets](https://github.com/yt-dlp/yt-dlp#preset-aliases).
- [yt-dlp cookie input](https://github.com/yt-dlp/yt-dlp/wiki/FAQ#how-do-i-pass-cookies-to-yt-dlp).
- [Apple Share Sheet Shortcuts](https://support.apple.com/guide/shortcuts/launch-a-shortcut-from-another-app-apd163eb9f95/ios).
- [Apple HTTP requests from Shortcuts](https://support.apple.com/guide/shortcuts/request-your-first-api-apd58d46713f/ios).
- [Chromium extension context menus](https://developer.chrome.com/docs/extensions/reference/api/contextMenus).
