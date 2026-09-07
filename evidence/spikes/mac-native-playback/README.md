# Native Mac playback sanity check

This is a small AppKit/AVKit experiment, not the Mac application architecture.
It reads a downloaded **published** generation unchanged: original manifest,
silent video MP4, and all six M4A stems. `AVMutableComposition` places the seven
tracks at time zero. `AVAudioMix` applies each manifest trim and user fader;
one `AVPlayer` supplies the common playback/seek timeline. No media is exported
or transcoded by this player. There are no third-party dependencies.

The window provides video, play/pause, seeking, six level controls, mute/solo,
and mix reset. It starts paused with master volume at 35%. Faders attenuate
from the published default, so reset does not discard the manifest trim.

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
