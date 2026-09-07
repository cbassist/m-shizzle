import AppKit
import AVFoundation
import AVKit

// Small compatibility experiment: read the published files unchanged, and put
// video and six audio tracks on a single native composition timeline.
struct Stem: Decodable {
    let id: String
    let name: String
    let file: String
    let default_gain_db: Double?
}

struct Manifest: Decodable {
    let title: String
    let artist: String
    let duration: Double
    let video: String
    let stems: [Stem]
}

enum ProbeError: Error, CustomStringConvertible {
    case invalid(String)
    var description: String {
        switch self { case .invalid(let message): return message }
    }
}

struct Package {
    let root: URL
    let manifest: Manifest
    init(_ manifestURL: URL) throws {
        root = manifestURL.deletingLastPathComponent().resolvingSymlinksInPath()
        manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
        guard manifest.duration.isFinite, manifest.duration > 0,
              manifest.stems.count == 6,
              Set(manifest.stems.map(\.id)) == Set(["vocals", "drums", "bass", "guitar", "piano", "shizzle"])
        else { throw ProbeError.invalid("Expected a positive duration and six canonical stems") }
        for stem in manifest.stems {
            guard (stem.default_gain_db ?? 0).isFinite else {
                throw ProbeError.invalid("Invalid manifest gain")
            }
        }
    }
    func file(_ relative: String) throws -> URL {
        guard !relative.hasPrefix("/"), !relative.contains(":") else {
            throw ProbeError.invalid("This experiment needs the original local S3 package")
        }
        let url = root.appendingPathComponent(relative).resolvingSymlinksInPath()
        guard url.path.hasPrefix(root.path + "/"), FileManager.default.fileExists(atPath: url.path)
        else { throw ProbeError.invalid("Missing file or path outside package: \(relative)") }
        return url
    }
}

@MainActor
final class NativeSession {
    let package: Package
    let composition = AVMutableComposition()
    var audioTracks: [AVMutableCompositionTrack] = []
    var faders = Array(repeating: Float(1), count: 6)
    var muted = Array(repeating: false, count: 6)
    var solo: Int? = nil
    let player = AVPlayer()
    var item: AVPlayerItem!

    init(package: Package) async throws {
        self.package = package
        let duration = CMTime(seconds: package.manifest.duration, preferredTimescale: 44100)
        let videoAsset = AVURLAsset(url: try package.file(package.manifest.video))
        guard let sourceVideo = try await videoAsset.loadTracks(withMediaType: .video).first,
              let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw ProbeError.invalid("Video track is missing") }
        let videoRange = try await sourceVideo.load(.timeRange)
        try video.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, videoRange.end)), of: sourceVideo, at: .zero)
        video.preferredTransform = try await sourceVideo.load(.preferredTransform)
        for stem in package.manifest.stems {
            let asset = AVURLAsset(url: try package.file(stem.file))
            guard let source = try await asset.loadTracks(withMediaType: .audio).first,
                  let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw ProbeError.invalid("Missing audio track: \(stem.id)") }
            let range = try await source.load(.timeRange)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, range.end)), of: source, at: .zero)
            audioTracks.append(track)
        }
        item = AVPlayerItem(asset: composition)
        item.forwardPlaybackEndTime = duration
        updateMix()
        player.replaceCurrentItem(with: item)
        player.volume = 0.35
    }

    func mix() -> AVAudioMix {
        let mix = AVMutableAudioMix()
        mix.inputParameters = audioTracks.enumerated().map { index, track in
            let parameters = AVMutableAudioMixInputParameters(track: track)
            let trim = Float(pow(10, (package.manifest.stems[index].default_gain_db ?? 0) / 20))
            let audible = !muted[index] && (solo == nil || solo == index)
            parameters.setVolume(audible ? trim * faders[index] : 0, at: .zero)
            return parameters
        }
        return mix
    }

    func updateMix() { item?.audioMix = mix() }
    func seek(_ seconds: Double) async -> Bool {
        let target = CMTime(seconds: max(0, min(seconds, package.manifest.duration)), preferredTimescale: 44100)
        return await player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

func decodeAudio(_ url: URL) throws -> [String: Any] {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192)
    else { throw ProbeError.invalid("Cannot allocate native decode buffer") }
    var frames: Int64 = 0
    var peak: Float = 0
    while file.framePosition < file.length {
        let requested = AVAudioFrameCount(min(Int64(buffer.frameCapacity), file.length - file.framePosition))
        try file.read(into: buffer, frameCount: requested)
        if buffer.frameLength == 0 { throw ProbeError.invalid("Audio decoder stopped before the declared end") }
        frames += Int64(buffer.frameLength)
        if let channels = buffer.floatChannelData {
            for channel in 0..<Int(buffer.format.channelCount) {
                for sample in 0..<Int(buffer.frameLength) {
                    let value = channels[channel][sample]
                    guard value.isFinite else { throw ProbeError.invalid("Non-finite decoded sample") }
                    peak = max(peak, abs(value))
                }
            }
        }
    }
    guard frames > 0 else { throw ProbeError.invalid("Empty decoded audio") }
    return ["frames": frames, "sample_rate": file.processingFormat.sampleRate,
            "channels": file.processingFormat.channelCount,
            "duration": Double(frames) / file.processingFormat.sampleRate,
            "peak": peak, "full_native_decode": true]
}

func decodeVideo(_ url: URL) async throws -> [String: Any] {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first
    else { throw ProbeError.invalid("No video track") }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? ProbeError.invalid("Video decoder did not start") }
    var frames = 0
    var first = Double.nan, last = Double.nan
    while let sample = output.copyNextSampleBuffer() {
        let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
        if frames == 0 { first = time }
        last = time
        frames += 1
    }
    guard reader.status == .completed, frames > 0 else {
        throw reader.error ?? ProbeError.invalid("Incomplete native video decode")
    }
    let size = try await track.load(.naturalSize)
    return ["frames": frames, "width": size.width, "height": size.height,
            "first_frame_seconds": first, "last_frame_seconds": last, "full_native_decode": true]
}

@MainActor
func decodeMix(_ session: NativeSession) throws -> [String: Any] {
    let reader = try AVAssetReader(asset: session.composition)
    let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM,
        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2]
    let output = AVAssetReaderAudioMixOutput(audioTracks: session.audioTracks, audioSettings: settings)
    output.audioMix = session.mix()
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? ProbeError.invalid("Mix decoder did not start") }
    var frames = 0
    while let buffer = output.copyNextSampleBuffer() { frames += CMSampleBufferGetNumSamples(buffer) }
    guard reader.status == .completed, frames > 0 else {
        throw reader.error ?? ProbeError.invalid("Incomplete native mix decode")
    }
    return ["frames": frames, "duration": Double(frames) / 44100,
            "audio_tracks": session.audioTracks.count, "manifest_gains_applied": true,
            "full_native_decode": true]
}

@MainActor
func probe(_ manifestURL: URL, reportURL: URL) async throws {
    let package = try Package(manifestURL)
    var stems: [String: Any] = [:]
    for stem in package.manifest.stems {
        stems[stem.id] = try decodeAudio(package.file(stem.file))
        print("Native audio decode passed: \(stem.id)")
    }
    let video = try await decodeVideo(package.file(package.manifest.video))
    print("Native video decode passed")
    let session = try await NativeSession(package: package)
    let mix = try decodeMix(session)
    print("Native six-stem composition decode passed")
    // Silent real-time transport exercise. Listening is a separate user check.
    session.player.isMuted = true
    for _ in 0..<100 {
        if session.item.status != .unknown { break }
        try await Task.sleep(for: .milliseconds(100))
    }
    guard session.item.status == .readyToPlay else {
        throw session.item.error ?? ProbeError.invalid("AVPlayer did not become ready")
    }
    var transport: [[String: Any]] = []
    for target in [0.0, package.manifest.duration * 0.65, 5.0] {
        guard await session.seek(target) else { throw ProbeError.invalid("Native seek did not finish") }
        let actual = session.player.currentTime().seconds
        session.player.play()
        try await Task.sleep(for: .seconds(2))
        session.player.pause()
        let stopped = session.player.currentTime().seconds
        guard stopped > actual + 0.5, abs(actual - target) < 0.1 else {
            throw ProbeError.invalid("Native transport failed to advance or seek accurately")
        }
        transport.append(["requested_seconds": target, "seek_seconds": actual,
                          "paused_seconds": stopped, "advanced_seconds": stopped - actual])
    }
    let result: [String: Any] = ["title": package.manifest.title, "artist": package.manifest.artist,
        "declared_duration": package.manifest.duration, "stems": stems, "video": video,
        "native_mix": mix, "transport": transport,
        "framework": "Apple AVFoundation / AVFAudio", "transcoded": false,
        "listening_verified": false, "timestamp": ISO8601DateFormatter().string(from: Date())]
    try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]).write(to: reportURL)
    print("PASS: native decoding, mixing, playback advancement and forward/backward seeking. Report: \(reportURL.path)")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var session: NativeSession?
    let status = NSTextField(labelWithString: "Loading local package…")
    let video = AVPlayerView()
    let root = NSStackView()

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Shizzle — Native Playback Check"
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 9
        root.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(root)
        NSLayoutConstraint.activate([root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor)])
        root.addArrangedSubview(status)
        video.controlsStyle = .inline
        root.addArrangedSubview(video)
        video.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32).isActive = true
        video.heightAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Task {
            do {
                guard let reference = Bundle.main.url(forResource: "manifest-path", withExtension: "txt") else {
                    throw ProbeError.invalid("Set the app resource manifest-path.txt to a downloaded package")
                }
                let path = try String(contentsOf: reference, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                let session = try await NativeSession(package: Package(URL(fileURLWithPath: path)))
                self.session = session
                video.player = session.player
                status.stringValue = "\(session.package.manifest.artist) — \(session.package.manifest.title) · Local files · Native playback"
                buildControls(session)
            } catch { status.stringValue = "Could not load: \(error)" }
        }
    }

    func button(_ title: String, _ selector: Selector, tag: Int = 0) -> NSButton {
        let button = NSButton(title: title, target: self, action: selector)
        button.tag = tag
        return button
    }

    func buildControls(_ session: NativeSession) {
        let transport = NSStackView(views: [button("Play / Pause", #selector(togglePlay)),
            button("−30 seconds", #selector(skip), tag: -30), button("+30 seconds", #selector(skip), tag: 30),
            button("Restart", #selector(restart)), button("Reset mix", #selector(resetMix))])
        root.addArrangedSubview(transport)
        for (index, stem) in session.package.manifest.stems.enumerated() {
            let label = NSTextField(labelWithString: stem.name)
            label.widthAnchor.constraint(equalToConstant: 90).isActive = true
            let slider = NSSlider(value: 1, minValue: 0, maxValue: 1, target: self, action: #selector(changeGain))
            slider.tag = index
            slider.setAccessibilityLabel("\(stem.name) level")
            slider.widthAnchor.constraint(equalToConstant: 420).isActive = true
            let mute = button("Mute \(stem.name)", #selector(muteStem), tag: index)
            mute.setButtonType(.toggle)
            let solo = button("Solo \(stem.name)", #selector(soloStem), tag: index)
            solo.setButtonType(.toggle)
            root.addArrangedSubview(NSStackView(views: [label, slider, mute, solo]))
        }
        root.addArrangedSubview(NSTextField(labelWithString: "Published files unchanged. Manifest trim is preserved. Master volume starts at 35%."))
    }

    @objc func togglePlay() {
        guard let session else { return }
        session.player.rate == 0 ? session.player.play() : session.player.pause()
    }
    @objc func skip(_ sender: NSButton) {
        guard let session else { return }
        Task { _ = await session.seek(session.player.currentTime().seconds + Double(sender.tag)) }
    }
    @objc func restart() { guard let session else { return }; Task { _ = await session.seek(0) } }
    @objc func changeGain(_ sender: NSSlider) {
        session?.faders[sender.tag] = sender.floatValue
        session?.updateMix()
    }
    @objc func muteStem(_ sender: NSButton) {
        session?.muted[sender.tag] = sender.state == .on
        session?.updateMix()
    }
    @objc func soloStem(_ sender: NSButton) {
        guard let session else { return }
        session.solo = sender.state == .on ? sender.tag : nil
        for row in root.arrangedSubviews.compactMap({ $0 as? NSStackView }) {
            for button in row.arrangedSubviews.compactMap({ $0 as? NSButton }) where button.action == #selector(soloStem) {
                button.state = button.tag == session.solo ? .on : .off
            }
        }
        session.updateMix()
    }
    @objc func resetMix() {
        guard let session else { return }
        session.faders = Array(repeating: 1, count: 6)
        session.muted = Array(repeating: false, count: 6)
        session.solo = nil
        for row in root.arrangedSubviews.compactMap({ $0 as? NSStackView }) {
            for view in row.arrangedSubviews {
                if let slider = view as? NSSlider { slider.doubleValue = 1 }
                if let button = view as? NSButton { button.state = .off }
            }
        }
        session.updateMix()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct Main {
    @MainActor static func main() async {
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--probe" {
            do { try await probe(URL(fileURLWithPath: CommandLine.arguments[2]), reportURL: URL(fileURLWithPath: CommandLine.arguments[3])) }
            catch { print("FAIL: \(error)"); exit(1) }
        } else {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.regular)
            app.run()
            withExtendedLifetime(delegate) {}
        }
    }
}
