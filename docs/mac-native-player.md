# Native Mac player

The Mac app uses the same shared catalog and published media as the website.
The catalog resolves active generations; their S3-backed delivery URLs supply
unaltered media to a verified local cache. Shared-track playback does not scan S3 to invent a second catalog, separate
stems, transcode, or change published trim. The separate local import worker
processes newly submitted sources.

The user confirmed Star Wars playback at the other end and authorized native
player changes around that fixed package. Both interface specifications and
all 15 retained source/package/media hashes remain unchanged.

## Build and open

```sh
bash evidence/spikes/mac-native-playback/build.sh
```

Open `output/mac-native-playback/Shizzle Native Check.app`. Its window is named
**Shizzle**; the existing bundle identifier and build directory are retained
so app-specific audio routing and the saved package continue to work.

No new dependencies, system settings, credentials, or deployment are required.
The implementation is AppKit/AVKit in `evidence/spikes/mac-native-playback/`.

## Video stage and drawers

The native layout now follows the web player: the video fills the window at its
original aspect ratio. Library opens on the left and six horizontal stem rows
open on the right. Move to either edge to reveal its drawer; move away to close
it after a short grace period. Clicking a drawer button or using the keyboard
keeps it open until Close or Escape. The video never resizes when a drawer opens.

Navigation and transport overlay the stage and hide after 2.5 seconds of idle
playback. Mouse interaction reveals them. Pausing, opening a drawer, or keyboard
control keeps controls visible. Full screen expands the same stage; Devices
retains the separate projector/display presentation and independent audio output.

**Jobs** opens the real shared server pipeline, with a **Local imports** button
for the Mac queue. Shared job refresh runs only while its drawer is visible.
The catalog stays authoritative; loading a shared track still resolves and
verifies its immutable generation into the existing local cache.

## Add source on the Mac

**Add source** accepts a dropped/chosen video or a YouTube video link, with
editable title and artist. **Process on this Mac** creates a durable job under
`~/Library/Application Support/Shizzle/imports/<id>/`. It downloads through the
existing loopback acquisition service, or copies the chosen file, validates an
audio/video source (2 GiB / 30 minutes maximum), runs the existing six-stem MPS
separator, and reuses the lossless validator and browser delivery converter.
Only a complete, audited delivery manifest enables **Load local result**.

Processing runs separately from the UI, one job at a time across app instances.
Closing the dialog or app does not cancel a running worker. Reopening the dialog
shows its stored stages. A worker that has exited unexpectedly is shown as
interrupted; a fresh submission creates a separate attempt, preserving prior
files. A Mac restart does not automatically resume incomplete separation.

This prototype uses the repository path recorded by `build.sh` and the existing
local environments in `evidence/spikes/mac-stem-separation/.venv` and
`library/.venv`. It requires installed FFmpeg/ffprobe, cached Demucs weights, and
`sh ingest/start.sh` for YouTube acquisition. It does not install dependencies
or require cloud credentials. It is not yet a standalone distributable app.

**Shared-library contribution is implemented behind server rollout.** New
imports automatically publish their completed delivery package when the API and
worker have `SHIZZLE_COMPLETED_IMPORTS_ENABLED=true`. Local readiness stays
separate from upload/publication status. The Mac retains results and retries
publication without processing them again. Historical imports require selecting
**Publish finished result** explicitly. Publication continues while the app is
open and resumes after relaunch; Library sign-in supplies its existing token.

Selected shared-library songs are saved permanently on this Mac. Browsing never
downloads the whole library. Metadata-only changes update the local manifest
without fetching unchanged media; corrupt/missing files alone are downloaded
again. There is no automatic cache eviction. See [Shared library](shared-library.md)
for the data-flow diagrams, physical storage, API, rollout and recovery details.

## iPad remote

Click **iPad remote** for the existing web remote's address and QR code:
<https://shizzle.systems/remote>. Open it in Safari on the iPad and use the same
Shizzle passcode when prompted. Keep the Mac app open. Stem levels, mute, solo
and master volume use the existing authenticated relay in both directions.
The iPad page plays no audio and needs no direct connection to the projector.
The current relay applies to connected players; it does not offer device rooms.

## Keyboard controls

| Keys | Action |
|---|---|
| Command-L / Command-F | Library / search |
| Up, Down in library | Select a row; Down from search enters the results |
| Return on a library row | Load the selected song |
| 1–6 | Focus a stem, with a visible channel outline |
| Left, Right with a stem focused | Previous/next stem, wrapping at the ends |
| Up, Down with a stem focused | Adjust level by 5 percentage points |
| Shift-Up, Shift-Down | Fine adjustment by 1 percentage point |
| M, or Space on a stem fader | Toggle its mute |
| S with a stem focused | Toggle its solo; multiple solos are supported |
| Tab / Shift-Tab | Move focus; faders link through all six channels to master |
| Escape | Close the drawer and return focus to the video stage |
| Space elsewhere | Play/pause; a focused button retains its normal activation |
| Command-P | Play/pause from any control |
| Command-0 | Reset stem mix, preserving published trim and master volume |
| Command-R | Restart at zero, retaining paused/playing state |
| Command-2 / Command-1 | Present video / bring it back to Now Playing |
| Command-3 / Command-4 | Shared jobs / Devices |
| L / M / / | Open library / mixer / Add source (outside text fields and stem controls) |
| Command-/ | In-app keyboard guide |

Search and text editing retain numbers, spaces and letters. No global keyboard
hook or system keyboard setting is changed. The tablet remote continues to use
the existing relay, and native changes publish the actual state back to it.

## Playback corrections

Native playback now adds the browser's fixed **−3 dB output headroom** while
preserving the manifest's shared trim, faders and master-volume semantics.
A finished song rewinds successfully before Play resumes; pending playback is
cancelled by Pause. Loading guards apply to keyboard and button handlers.

Native faders still attenuate to unity, and positive remote gains clamp to
0 dB. This is not a new limiter implementation or a promise of identical
browser DSP. The actual full-song native render is measured independently.

## Required verification

Use [TESTING.md](TESTING.md#native-mac-player) and the
[one-song acceptance procedure](mac-one-song-acceptance-handoff.md#prescribed-acceptance-using-the-same-candidate).
Keep every failed or unfinished item visible; command checks alone are not
full playback acceptance. The user restricted playback tests to Star Wars.

Fresh development evidence is in
`output/one-song-acceptance/2026-09-07/native-studio/`. The earlier failing
baseline remains in its parent directory. User confirmation of web playback
is retained as user-provided evidence; this change does not claim a newly
executed production browser campaign.

## Stage redesign verification (2026-09-07)

See [the stage checkpoint](../evidence/spikes/mac-native-playback/STAGE-RESULTS.md)
for command checks, the actual local import, and desktop/web remote observations.
These do not replace the prescribed listening, physical iPad, projector, or
production publication acceptance checks.
