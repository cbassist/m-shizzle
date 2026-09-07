import AppKit
import AVFoundation

// Mac-only regression checks against a real, already-downloaded package. These
// do not open windows, connect to the relay, or change system audio settings.
@MainActor
func playerChecks(_ manifest: URL) async throws {
    _ = NSApplication.shared
    let app = AppDelegate()
    app.remote = RemoteMixer(library: app.library)
    app.session = try await NativeSession(package: Package(manifest))
    app.currentTitle = "Native check"
    let session = app.session!
    let vocals = session.package.manifest.stems.firstIndex { $0.id == "vocals" }!
    let bass = session.package.manifest.stems.firstIndex { $0.id == "bass" }!
    var count = 0
    func check(_ passed: Bool, _ message: String) throws {
        guard passed else { throw ProbeError.invalid("Regression failed: \(message)") }
        count += 1
    }
    try check(app.applyRemote(["type": "mix", "stem": "vocals", "gainDb": -6.0]), "accept remote fader")
    try check(abs(session.faders[vocals] - 0.5011872) < 0.00001, "remote dB conversion")
    try check(!app.applyRemote(["type": "mix", "stem": "vocals", "gainDb": true]), "reject boolean gain")
    try check(!app.applyRemote(["type": "mix", "stem": "unknown", "gainDb": 0]), "reject unknown stem")
    try check(!app.applyRemote(["type": "mix", "stem": "vocals", "gainDb": Double.nan]), "reject non-finite gain")
    try check(!app.applyRemote(["type": "master", "value": 2]), "reject invalid master")
    try check(!app.applyRemote(["type": "mute", "stem": "vocals", "on": 1]), "reject numeric mute")
    try check(app.applyRemote(["type": "mute", "stem": "vocals", "on": true]) && session.muted[vocals], "remote mute")
    try check(app.applyRemote(["type": "solo", "stem": "vocals", "on": true]), "first solo")
    try check(app.applyRemote(["type": "solo", "stem": "bass", "on": true]) && session.solos[vocals] && session.solos[bass], "multiple solos match web semantics")
    try check(app.applyRemote(["type": "master", "value": 0.25]) && session.player.volume == 0.25, "remote master")
    let before = session.package.manifest.stems.map { $0.default_gain_db ?? 0 }
    app.resetMix()
    try check(session.faders.allSatisfy { $0 == 1 } && !session.muted.contains(true) && !session.solos.contains(true), "reset stems")
    try check(session.package.manifest.stems.map { $0.default_gain_db ?? 0 } == before, "preserve published trim")
    try check(session.player.volume == 0.25, "reset leaves master alone")
    let snapshot = app.mixSnapshot()
    try check(JSONSerialization.isValidJSONObject(snapshot) && (snapshot["gains"] as? [String: Double])?.count == 6, "valid wire snapshot")
    try check(!app.applyRemote(["type": "state", "master": 1]), "ignore competing player snapshots")

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("shizzle-check-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("test.bin")
    try Data("integrity fixture".utf8).write(to: file)
    let (hash, size) = try SharedLibrary.hash(file)
    let valid = MediaDownload(file: "test.bin", url: URL(string: "https://shizzle.systems/test")!, expectedHash: hash, expectedBytes: size)
    try check((try SharedLibrary.validate(valid, at: file))["published_hash_verified"] as? Bool == true, "accept matching published integrity")
    try Data("changed bytes".utf8).write(to: file)
    try check((try? SharedLibrary.validate(valid, at: file)) == nil, "reject corrupt cache bytes")
    app.remote.stop()
    print("PASS: \(count) native mixer/protocol/integrity checks")
}
