# Native Mac player

The current interface, keyboard controls and acceptance commands are documented
in [the native player guide](../../../docs/mac-native-player.md). The original
bundle name is retained for cache/output preference continuity.

This is a working AppKit/AVKit prototype for the Mac player. It uses the
existing website's shared library and remote mixer relay. It reads a downloaded **published** generation: manifest,
silent video MP4, and all six M4A stems. `AVMutableComposition` places the seven
tracks at time zero. `AVAudioMix` applies each manifest trim, fixed -3 dB playback headroom and user fader;
one `AVPlayer` supplies the common playback/seek timeline. No media is exported
or transcoded by this player. There are no third-party dependencies.

The window provides a library page, video, play/pause, seeking, six level controls, mute/solo,
mix reset, master volume, and a **Sound output** menu. It starts paused with master volume at 35%. Faders attenuate
from the published default, so reset does not discard the manifest trim.

## Shared library

Click **Library**, search or sort the existing catalog, select a row, and click
**Load selected track** (or double-click a row). Keyboard navigation and Return
also work. The catalog comes from `https://shizzle.systems/api/library` and
each track's active generation comes from its existing manifest API. There is
no second library database and no S3-prefix scan guessing which generation is active.

The player downloads the seven media files using the website's delivery URLs
and keeps them in `~/Library/Application Support/Shizzle/player/tracks/`.
It checks published hashes and sizes where present, verifies cache bytes
before reuse, and finishes the package before handing it to native playback.
The local manifest replaces expiring media URLs with relative paths, retaining
the other manifest fields. Media bytes are unchanged. Tokens and signed media
URLs are not written into the download receipt. A cached song can reopen
locally; refreshing the catalog or resolving a selected song's active generation
requires the shared API. Loading another song preserves the current stem mix.

If the API requires sign-in, the library asks for the same website passcode.
The device token stays in memory for that app session. This prototype does not
save credentials, modify the cloud library, submit processing jobs, or upload files.

## Video on the LG, controls on the Dell

Select **LG TV** under **Video display**, **DELL P2418HZm** under
**Controls display**, and click **Show video full screen**. The existing video
view moves into a borderless window covering the selected display, while the
mixer stays in its own window. There is still one AVPlayer, one timeline, and
one audio output. Seeking, track changes, and stem controls operate on that same
session. Sound output remains independently selectable, including Harbinger.

**Bring video back** restores the embedded preview. **Window → Focus video
display** (Command-2) focuses the video window; Escape returns it to the mixer.
Command-1 also brings it back. Display lists update on display changes; losing
the video display restores the preview. The app changes no display mirroring,
Spaces, global full-screen, or system audio settings. Presentation mode starts
off on launch; the chosen video display is remembered.

## iPad / web remote mixer

Open the existing **https://shizzle.systems/remote** on the iPad or another
browser and use its normal sign-in. The Mac connects outward to the existing
`wss://shizzle.systems/api/remote/ws` relay and announces its actual track and
mix state. Remote fader, mute, solo, and master commands update the native
player; local changes are sent back to the remote. Multiple solos follow the
web player's behavior. No Mac listening port or new remote-control service is needed.

This uses the website's existing single shared remote room. It does not add
per-player pairing. Native faders in this AVAudioMix prototype attenuate up
to unity; positive-gain commands from the web remote clamp to 0 dB and the
actual value is sent back. Published trim remains applied. Internet access is
needed for remote control, while a loaded track continues locally if it drops.

## Sound output

Choose **Harbinger Mixer**, another connected output, or **System default** on
the Devices page. The explicit device choice is saved
by its persistent Core Audio UID and restored when the app opens again.
System default follows the Mac's current output; choosing a named device
routes this player's full stereo mix to that device. It does not change the
Mac's default output, other applications, or device volume.

The menu refreshes connected output devices every two seconds. If the selected
device becomes unavailable, the player pauses and mutes when the refresh
detects it, retaining the selection. Reconnect it or choose another output,
then press Play. Reconnection does not automatically resume playback.
The output picker uses Apple's built-in Core Audio and
[`AVPlayer.audioOutputDeviceUniqueID`](https://developer.apple.com/documentation/avfoundation/avplayer/audiooutputdeviceuniqueid).
It needs no additional packages or microphone permission.

## Build and test an actual downloaded generation

Keep runtime media and generated reports beneath the gitignored `output/`.
Use the original S3 manifest with relative paths, not the API response containing
expiring CDN links. Retrieve the active generation selected from the library
database, preserve object bytes, and record S3 keys, sizes and SHA-256 hashes
without credentials or signed query strings. Verify hashes against published
integrity entries where present. Do not change S3 objects, bucket policy or
production configuration for this test.

From the repository root, with `output/mac-native-playback/track/` populated:

```sh
bash evidence/spikes/mac-native-playback/build.sh output/mac-native-playback/track/manifest.json
"output/mac-native-playback/Shizzle Native Check.app/Contents/MacOS/NativePlayback" \
  --probe output/mac-native-playback/track/manifest.json \
  output/mac-native-playback/track-report.json
```

Open the generated `.app` for listening. The `--probe` mode does not open a
window. It fully decodes every stem with `AVAudioFile`, every video frame with
`AVAssetReader`, and the combined composition with `AVAssetReaderAudioMixOutput`.
It then exercises muted real-time `AVPlayer` playback, pause, and exact forward
and backward seeks. Reports describe decoded frames, duration, and transport
positions. They explicitly leave listening unverified.

To exercise playback with an explicit output device, list the connected UIDs
and supply one to the output probe (these are local device identifiers):

```sh
"output/mac-native-playback/Shizzle Native Check.app/Contents/MacOS/NativePlayback" --outputs
"output/mac-native-playback/Shizzle Native Check.app/Contents/MacOS/NativePlayback" \
  --probe-output output/mac-native-playback/track/manifest.json \
  'DEVICE_UID_FROM_OUTPUTS' output/mac-native-playback/output-report.json
```

The probe checks output selection readback and that the system default stays
unchanged while performing the same native decode and muted transport checks.
Physical output and Bluetooth A/V synchronization still require listening.

## Repeatable checks

The native regression command exercises remote command validation, dB
conversion, multiple solos, master volume, reset/trim preservation, wire
snapshots, and rejection of corrupted cache bytes. It does not connect to the
remote relay or open any windows:

```sh
"output/mac-native-playback/Shizzle Native Check.app/Contents/MacOS/NativePlayback" \
  --checks '/path/to/downloaded/manifest.json'
```

To select a real track from the shared API, download or verify its cache, and
run the full native decode/transport probe:

```sh
"output/mac-native-playback/Shizzle Native Check.app/Contents/MacOS/NativePlayback" \
  --library-probe 05ced267-c681-48c8-a8a7-3bc7c4e5f10e \
  output/mac-native-playback/shared-library-report.json
```

For GUI acceptance, use Library to search and load another song, exercise the
LG/Dell split and Bring video back, and change controls in both the native
window and the existing `/remote` page. Compare the visible states. The command
probes do not replace these GUI checks or a physical listening check.

Use the app's Application Support cache for normal playback. An old test
package under Documents can trigger a macOS folder-access prompt. File loading
is off the UI thread so a slow or gated read cannot freeze the controls.

## Acceptance boundary

- The real package must come directly from S3, with download provenance recorded.
- All six stems and video must fully decode through the native frameworks.
- The composition must play and seek using those files without re-encoding.
- Listen to the real track and exercise mute, solo, levels, restart, and seeking;
  observe video/audio synchronization. Decode success alone is not a listening
  result or a long-session drift measurement.
- Preserve the source/generation identity and actual results in a dated report.

On 2026-09-06 the harness compiled with Apple Swift 6.3.3 on this Mac and passed
against an eight-second derivative of `fixtures/golden-30s.mp4`, with its audio
duplicated six times solely to exercise the six-track harness. That fixture
result **does not establish playback of a real S3 library track**. The subsequent
successful real S3 run is recorded in [RESULTS.md](RESULTS.md).

Apple references: [AVMutableComposition](https://developer.apple.com/documentation/avfoundation/avmutablecomposition),
[AVAudioMix](https://developer.apple.com/documentation/avfoundation/avaudiomix),
[AVPlayerView](https://developer.apple.com/documentation/avkit/avplayerview).
