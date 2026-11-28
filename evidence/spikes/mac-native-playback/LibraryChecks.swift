import Foundation
import CryptoKit

actor LibraryFixture {
    let trackID = "f442631f-2677-4700-bfca-6ebd2370d3b1"
    var title = "Original"
    var generation = 1
    var requests: [String] = []
    var failDownload = false
    let roles = ["vocals", "drums", "bass", "guitar", "piano", "shizzle"]
    var files: [String] { ["video.mp4"] + roles.map { "stems/\($0).m4a" } }
    func bytes(_ file: String) -> Data { Data(("fixture: " + file).utf8) }
    func manifest(_ id: String) throws -> Data {
        let base = "https://fixture.cloudfront.net/tracks/\(id)/\(generation)/"
        let value: [String: Any] = ["track_id": id, "generation": generation, "version": 3,
            "title": title, "artist": "Fixture", "duration": 10,
            "video": base + "video.mp4?Signature=" + UUID().uuidString,
            "stems": roles.map { ["id": $0, "name": $0, "file": base + "stems/\($0).m4a?Signature=" + UUID().uuidString, "default_gain_db": -6] as [String: Any] },
            "integrity": ["objects": files.map { ["file": $0, "bytes": bytes($0).count,
                "sha256": SHA256.hash(data: bytes($0)).map { String(format: "%02x", $0) }.joined()] as [String: Any] }]]
        return try JSONSerialization.data(withJSONObject: value)
    }
    func download(_ url: URL) throws -> (URL, URLResponse) {
        if failDownload { throw CocoaError(.fileWriteOutOfSpace) }
        let file = files.first { url.path.hasSuffix("/" + $0) }!
        requests.append(file)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try bytes(file).write(to: temporary)
        return (temporary, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    func rename() { title = "Corrected metadata" }
    func nextGeneration() { generation += 1 }
    func fail(_ value: Bool) { failDownload = value }
    func count() -> Int { requests.count }
}

func libraryChecks() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("shizzle-library-checks-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = LibraryFixture()
    let id = fixture.trackID
    func library() -> SharedLibrary {
        SharedLibrary(cacheURL: root, manifestLoader: { try await fixture.manifest($0) }, mediaDownloader: { try await fixture.download($0) })
    }
    func check(_ success: Bool, _ message: String) throws {
        guard success else { throw ProbeError.invalid(message) }
    }
    let first = try await library().package(trackID: id, progress: { _ in })
    try check(await fixture.count() == 7, "First selection must download exactly seven media files")
    let otherID = "5f336bb5-61a4-45a6-9f9f-d4253b0cc843"
    _ = try await library().package(trackID: otherID, progress: { _ in })
    try check(await fixture.count() == 14, "Only the second selected song should download")
    await fixture.rename()
    let replay = try await library().package(trackID: id, progress: { _ in })
    try check(await fixture.count() == 14 && replay == first, "Restart and changed signed links must reuse saved media")
    let metadata = try JSONSerialization.jsonObject(with: Data(contentsOf: replay)) as! [String: Any]
    try check(metadata["title"] as? String == "Corrected metadata", "Metadata must reconcile locally")
    _ = try await library().package(trackID: id, progress: { _ in })
    try check(await fixture.count() == 14, "Reconciled metadata must not repeatedly invalidate the cache")
    try Data("corrupt".utf8).write(to: first.deletingLastPathComponent().appendingPathComponent("stems/bass.m4a"))
    _ = try await library().package(trackID: id, progress: { _ in })
    try check(await fixture.count() == 15, "Repair must download only the corrupt file")
    await fixture.nextGeneration(); await fixture.fail(true)
    var failed = false
    do { _ = try await library().package(trackID: id, progress: { _ in }) }
    catch { failed = true }
    try check(failed && FileManager.default.fileExists(atPath: first.path), "Failed newer generation must retain old songs")
    await fixture.fail(false)
    let next = try await library().package(trackID: id, progress: { _ in })
    try check(next != first && FileManager.default.fileExists(atPath: first.path), "New generation must preserve old generation")
    let beforeAdoption = await fixture.count()
    let contributedID = "97cb9079-e99c-4b93-ae9c-b03cd6e7e06c"
    _ = try await library().package(trackID: contributedID, localCandidate: next.deletingLastPathComponent(), progress: { _ in })
    try check(await fixture.count() == beforeAdoption, "Own published result must be adopted without media downloads")
    print("PASS: selected-only downloads, replay after restart, metadata reconciliation, expired links, selective repair, failed download retention, generation retention")
}

actor ContributionFixture {
    let identifier = "6a72aaac-5dd6-487c-adb5-287f3260bdbd"
    let trackID = "f442631f-2677-4700-bfca-6ebd2370d3b1"
    var status = "uploading"
    var submitted = 0
    var uploaded = Set<String>()
    var attempts = 0
    var failedOnce = false
    let media: LibraryFixture
    init(media: LibraryFixture) { self.media = media }
    func api(_ path: String, _ body: Data?) async throws -> Data {
        if path == "api/imports" { submitted += 1 }
        if path.hasSuffix("/finalize") { status = "ready" }
        var result: [String: Any] = ["importId": identifier, "status": status]
        if status == "ready" { result["trackId"] = trackID; result["generation"] = 1 }
        if path.hasSuffix("/uploads") {
            result["uploads"] = await media.files.filter { !uploaded.contains($0) }.map { file in
                ["file": file, "bytes": Data(("fixture: " + file).utf8).count,
                 "sha256": SHA256.hash(data: Data(("fixture: " + file).utf8)).map { String(format: "%02x", $0) }.joined(),
                 "url": "https://fixture.s3.amazonaws.com/" + file,
                 "headers": [:]] as [String: Any]
            }
        }
        return try JSONSerialization.data(withJSONObject: result)
    }
    func upload(_ item: ContributionUpload, _ path: URL) throws {
        attempts += 1
        if uploaded.count == 1 && !failedOnce {
            failedOnce = true
            throw ProbeError.invalid("Simulated interruption")
        }
        uploaded.insert(item.file)
    }
    func counts() -> (Int, Int, Int) { (submitted, uploaded.count, attempts) }
}

@MainActor
func publicationChecks() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("shizzle-contribution-checks-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let jobs = root.appendingPathComponent("imports")
    let job = jobs.appendingPathComponent("fixture")
    let delivery = job.appendingPathComponent("delivery")
    try FileManager.default.createDirectory(at: delivery.appendingPathComponent("stems"), withIntermediateDirectories: true)
    let media = LibraryFixture()
    for file in await media.files { try await media.bytes(file).write(to: delivery.appendingPathComponent(file)) }
    try await media.manifest(media.trackID).write(to: delivery.appendingPathComponent("manifest.json"))
    let state = job.appendingPathComponent("job.json")
    try JSONSerialization.data(withJSONObject: ["stage": "local_ready"]).write(to: state)
    let fixture = ContributionFixture(media: media)
    let library = SharedLibrary(cacheURL: root.appendingPathComponent("cache"),
        apiLoader: { try await fixture.api($0, $1) }, uploadHandler: { try await fixture.upload($0, $1) },
        manifestLoader: { try await media.manifest($0) }, mediaDownloader: { try await media.download($0) })
    let queue = PublicationQueue(library: library, root: jobs)
    queue.tick(); await queue.task?.value
    guard await fixture.counts().0 == 0 else { throw ProbeError.invalid("Historical imports must stay local") }
    try JSONSerialization.data(withJSONObject: ["stage": "local_ready", "automatic_publication": true]).write(to: state)
    queue.tick(); await queue.task?.value
    var receipt = queue.read(job.appendingPathComponent("publication.json"))
    guard receipt["status"] as? String == "retrying", receipt["importId"] as? String == fixture.identifier else {
        throw ProbeError.invalid("Interrupted upload must retain canonical import receipt")
    }
    receipt["retry_at"] = 0
    try queue.write(job, receipt)
    // New coordinator represents a fresh app launch; saved receipt resumes it.
    let restarted = PublicationQueue(library: library, root: jobs)
    restarted.tick(); await restarted.task?.value
    let counts = await fixture.counts()
    guard counts.0 == 1, counts.1 == 7, counts.2 == 8,
          restarted.read(job.appendingPathComponent("publication.json"))["status"] as? String == "ready",
          await media.count() == 0 else { throw ProbeError.invalid("Resumption must upload only missing files and adopt local result") }
    print("PASS: historical imports untouched, automatic publication, interrupted upload receipt, restart without duplicate submission, local adoption without download")
}
