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
