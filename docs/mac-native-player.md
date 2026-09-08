# Native Mac player

The Mac app uses the same shared catalog and published media as the website.
The catalog resolves active generations; their S3-backed delivery URLs supply
unaltered media to a verified local cache. The Mac player does not scan S3 to
invent a second catalog, separate stems, transcode, or change published trim.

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

## App views

- **Now playing:** native video preview, six channel strips, mute/solo, Reset,
  persistent transport and master volume. Video can move to a selected display
  while controls stay on the Mac's other screen.
- **Library:** full shared catalog, search, sorting, arrow-key navigation and
  Return to load. Media is cached by published track/generation, preserving
  integrity verification. Cached playback survives a network outage; a catalog
  refresh and resolving a new selection require the shared API.
- **Workflow:** real server job stages and event history, refreshed every five
  seconds while visible. Failed refreshes retain a visibly stale snapshot;
  no estimated progress is invented. Counts describe the displayed recent
  jobs (up to 200), with displayed and total counts shown. Selecting history
  does not load or play that job's track.
- **Devices:** independent audio output (including Harbinger), video/control
  display choices, shared web-remote connection, and a link to the existing
  local source-acquisition inbox.

The workflow page observes jobs reported by the shared API. It does not launch
processing or implement the proposed S3 drop-box import service. Publication
and library activation remain the web application's responsibility.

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
| Escape from a stem | Return focus to transport |
| Space elsewhere | Play/pause; a focused button retains its normal activation |
| Command-P | Play/pause from any control |
| Command-0 | Reset stem mix, preserving published trim and master volume |
| Command-R | Restart at zero, retaining paused/playing state |
| Command-2 / Command-1 | Present video / bring it back to Now Playing |
| Command-3 / Command-4 | Workflow / Devices |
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
