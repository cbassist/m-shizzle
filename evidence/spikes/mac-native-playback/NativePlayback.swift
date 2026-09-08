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
    static let fixedMasterHeadroomDb: Double = -3
    static let fixedMasterHeadroomLinear = Float(pow(10, fixedMasterHeadroomDb / 20))
    let package: Package
    let composition = AVMutableComposition()
    var audioTracks: [AVMutableCompositionTrack] = []
    var faders = Array(repeating: Float(1), count: 6)
    var muted = Array(repeating: false, count: 6)
    var solos = Array(repeating: false, count: 6)
    let player = AVPlayer()
    var item: AVPlayerItem!
    private var transportGeneration = 0
    private var pendingPlay: Task<Void, Never>?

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
            let audible = !muted[index] && (!solos.contains(true) || solos[index])
            parameters.setVolume(audible ? trim * Self.fixedMasterHeadroomLinear * faders[index] : 0, at: .zero)
            return parameters
        }
        return mix
    }

    func updateMix() { item?.audioMix = mix() }
    func play() {
        pendingPlay?.cancel(); transportGeneration += 1
        let generation = transportGeneration
        pendingPlay = Task { @MainActor [weak self] in
            guard let self else { return }
            let readyDeadline = ProcessInfo.processInfo.systemUptime + 15
            while self.item.status == .unknown && ProcessInfo.processInfo.systemUptime < readyDeadline {
                guard !Task.isCancelled, self.transportGeneration == generation else { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard self.item.status == .readyToPlay else { return }
            let duration = self.package.manifest.duration
            if self.player.currentTime().seconds >= duration - 0.05 {
                guard await self.seekInternal(0, generation: generation) else { return }
            }
            guard !Task.isCancelled, self.transportGeneration == generation,
                  self.item.status == .readyToPlay else { return }
            self.player.play()
            self.pendingPlay = nil
        }
    }
    func pause() {
        pendingPlay?.cancel(); pendingPlay = nil; transportGeneration += 1; player.pause()
    }
    func togglePlayPause() { pendingPlay != nil || player.rate != 0 ? pause() : play() }
    func seek(_ seconds: Double) async -> Bool {
        let target = CMTime(seconds: max(0, min(seconds, package.manifest.duration)), preferredTimescale: 44100)
        pendingPlay?.cancel(); pendingPlay = nil; transportGeneration += 1
        return await player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }
    private func seekInternal(_ seconds: Double, generation: Int) async -> Bool {
        let target = CMTime(seconds: max(0, min(seconds, package.manifest.duration)), preferredTimescale: 44100)
        let result = await player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        return result && transportGeneration == generation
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
func probe(_ manifestURL: URL, reportURL: URL, outputUID: String? = nil) async throws {
    let outputs = try AudioOutputs.connected()
    let systemOutputBefore = try AudioOutputs.defaultUID()
    if let outputUID, !outputs.contains(where: { $0.uid == outputUID }) {
        throw ProbeError.invalid("Requested audio output is not connected")
    }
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
    session.player.audioOutputDeviceUniqueID = outputUID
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
    guard session.player.audioOutputDeviceUniqueID == outputUID,
          try AudioOutputs.defaultUID() == systemOutputBefore else {
        throw ProbeError.invalid("Output selection readback or system default preservation failed")
    }
    let outputReport: [String: Any] = [
        "selection": outputUID == nil ? "system_default" : "explicit_device",
        "device_name": outputs.first(where: { $0.uid == (outputUID ?? systemOutputBefore) })?.name ?? "Unavailable",
        "player_selection_readback_matches": true, "system_default_unchanged": true,
        "audible_routing_verified": false]
    let result: [String: Any] = ["title": package.manifest.title, "artist": package.manifest.artist,
        "declared_duration": package.manifest.duration, "stems": stems, "video": video,
        "native_mix": mix, "transport": transport, "audio_output": outputReport,
        "framework": "Apple AVFoundation / AVFAudio", "transcoded": false,
        "listening_verified": false, "timestamp": ISO8601DateFormatter().string(from: Date())]
    try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]).write(to: reportURL)
    print("PASS: native decoding, mixing, playback advancement and forward/backward seeking. Report: \(reportURL.path)")
}

@main
struct Main {
    @MainActor static func main() async {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--fetch-track" {
            do {
                let path = try await SharedLibrary().package(trackID: CommandLine.arguments[2]) { print($0) }
                print(path.path)
            } catch { print("FAIL: shared library download: \(error)"); exit(1) }
        } else if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--library-checks" {
            do { try await libraryChecks(); try await publicationChecks() }
            catch { print("FAIL: library checks: \(error)"); exit(1) }
        } else if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--ui-checks" {
            do { try await nativeUIChecks(URL(fileURLWithPath: CommandLine.arguments[2])) }
            catch { print("FAIL: \(error)"); exit(1) }
        } else if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--checks" {
            do { try await playerChecks(URL(fileURLWithPath: CommandLine.arguments[2])) }
            catch { print("FAIL: \(error)"); exit(1) }
        } else if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--library-probe" {
            do {
                let library = SharedLibrary()
                let tracks = try await library.tracks()
                let id = CommandLine.arguments[2]
                guard let track = tracks.first(where: { $0.id == id }) else { throw ProbeError.invalid("Track is not in the shared library") }
                print("Shared library: \(tracks.count) tracks. Selected: \(track.title)")
                let manifest = try await library.package(trackID: id) { print($0) }
                try await probe(manifest, reportURL: URL(fileURLWithPath: CommandLine.arguments[3]))
            } catch { print("FAIL: shared library playback check: \(error)"); exit(1) }
        } else if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--outputs" {
            do {
                let data = try JSONEncoder().encode(AudioOutputs.connected())
                print(String(decoding: data, as: UTF8.self))
            } catch { print("FAIL: \(error)"); exit(1) }
        } else if CommandLine.arguments.count == 5, CommandLine.arguments[1] == "--probe-output" {
            do { try await probe(URL(fileURLWithPath: CommandLine.arguments[2]),
                reportURL: URL(fileURLWithPath: CommandLine.arguments[4]), outputUID: CommandLine.arguments[3]) }
            catch { print("FAIL: \(error)"); exit(1) }
        } else if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--probe" {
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
