# Real S3 package native playback check

Run: 2026-09-06 local / 2026-09-07 UTC, on this Apple Silicon Mac.

**Result: the tested published package works through the native Mac media
frameworks without changing its files.** This establishes compatibility for
this package, not a finished player or a comparative listening assessment.

Source: **Temple of the Dog - War Pigs (Black Sabbath cover) – Live in San
Francisco**, published generation 2 at
`s3://karaoke-pimpshizzle/tracks/0244dc21-af79-5797-acfd-2dd94aa09392/2/`.
The test selected a published generation; it did not query the live database to
establish which generation the web player currently selects.

- Retrieved the original manifest and seven media files directly from S3 using
  AWS CLI through Latchkey. No CDN URLs or media conversion were involved.
- Total media: **135,600,598 bytes**. Every size and SHA-256 matched its published
  manifest integrity entry.
- Six M4As fully decoded with `AVAudioFile`: stereo, 48 kHz,
  **22,223,184 frames per stem**, identical decoded lengths.
- Video fully decoded with `AVAssetReader`: **13,889 frames**, 1280×720,
  first presentation timestamp zero.
- The native six-track composition with manifest gain settings fully rendered
  through `AVAssetReaderAudioMixOutput` for **462.963 seconds**.
- `AVPlayer` became ready, advanced, paused, and completed exact seeks to 0,
  300.92595, and 5 seconds. Largest observed seek error was below 0.01 ms.
- Opened the native AppKit/AVKit window and observed video rendering. Exercised
  vocal mute, solo, level adjustment, forward seek, reset, and restart. The
  window was left reset and paused for the user's listening check.

Human listening quality and full-duration real-time A/V drift remain unverified.
All files were fully decoded; the real-time transport exercise used sample
positions rather than playing all 7:43 in real time.

Reproduction artifacts (gitignored runtime data):

- `output/mac-native-playback/track/`: unchanged manifest/media and
  `download-receipt.json` containing verified object keys/hashes.
- `output/mac-native-playback/track-report.json`: native decode/transport results.
- `output/mac-native-playback/Shizzle Native Check.app`: compiled test player.
- `NativePlayback.swift` and `build.sh`: retained source and rebuild command.

## Harbinger output selection

Follow-up on 2026-09-06 local / 2026-09-07 UTC:

- Built the output selector with the installed Apple Swift compiler, without
  third-party dependencies or compiler warnings.
- Core Audio enumerated Harbinger Mixer, DELL P2418HZm, LG TV, and Mac mini
  Speakers as stereo outputs, excluding the input-only microphone.
- The Harbinger was connected over Bluetooth. With it explicitly selected on
  `AVPlayer`, the unchanged S3 package again passed full native stem/video/mix
  decoding and playback/seek checks. The player retained the requested device
  UID, and the system default was unchanged across the automated probe.
- The local report is `output/mac-native-playback/harbinger-report.json`.
  It records `audible_routing_verified: false`: this was a muted transport
  check, not a claim that the physical mixer was heard.
- Verified the visible menu by switching the paused player to LG TV while
  the Mac's default output remained Harbinger, then selecting Harbinger again.
  Mix reset preserved the output choice. Closed and relaunched the app and
  confirmed that Harbinger was still explicitly selected. Left the app open
  and paused on the real S3 track for listening.

The original package compatibility result above remains unchanged. Physical
disconnect/reconnect handling and Bluetooth listening/synchronization require
a manual check with the mixer.

## Shared library, web remote, and two displays

Follow-up on 2026-09-06 local / 2026-09-07 UTC:

- The native library flyout retrieved the existing 27-track catalog from
  `https://shizzle.systems/api/library`. Search narrowed War Pigs to one result;
  keyboard selection and Load selected track downloaded and opened it. The
  manifest API selected generation 2, confirming the current library generation
  for the previously tested S3 package. All seven published sizes and SHA-256
  hashes matched again. No separate library database was created.
- A second active library track, Peter Frampton's Black Hole Sun,
  `05ced267-c681-48c8-a8a7-3bc7c4e5f10e`, generation 1, downloaded
  **105,387,162 media bytes** and passed full native stem, video, and composition
  decoding plus muted playback and seeking. Its manifest does not publish
  individual media hashes; locally computed receipt hashes protect subsequent
  cache reuse but do not establish published-hash provenance for that track.
  A repeated fetch verified and reused the cache.
- Cached packages live in the app's Application Support directory. The app
  opened and reopened cached content without another Documents access prompt.
  Package file loading runs off the main UI thread.
- Used the actual existing `https://shizzle.systems/remote` page in a desktop
  test browser: remote vocal mute appeared in the native controls, and a native
  vocal fader value of 0.5 appeared remotely as approximately -6.02 dB. Loading
  another library song updated the remote track while retaining the mix.
  This validates the existing remote page and relay with the Mac; a physical
  iPad was not used. Closed the test remote afterward.
- Observed the video in a borderless window covering the LG TV display and
  the separate mixer on the Dell. Command-2 focused the video; Escape restored
  the embedded preview. A muted transport check sought to 30 seconds, advanced
  in presentation mode, paused around 48 seconds, and returned the preview
  without resetting playback position. Harbinger remained explicitly selected.
- Left War Pigs paused at zero, video on LG, mixer on Dell, master at 35%, and
  sound output set to Harbinger.
- The native regression command passed **18 checks** covering remote input
  validation, fader conversion, mute/multiple solos/master, mix reset and trim,
  wire state, and rejection of corrupted media. The build completed without
  compiler warnings; shell syntax and whitespace checks passed.

Additional gitignored reports: `output/mac-native-playback/shared-library-report.json`
and `output/mac-native-playback/shared-library-cached-report.json`.

The native faders currently attenuate up to 0 dB; remote positive gain clamps
to 0 dB and reports the resulting value. The remote uses the website's existing
single shared room. Physical speaker routing, Bluetooth A/V synchronization,
display/device unplugging, and sustained playback drift were not established
by these automated checks. No processing jobs or cloud-library writes were made.
