import Foundation
import AppKit
import Darwin

struct Contribution: Decodable {
    let importId: String
    let status: String
    let errorCode: String?
    let trackId: String?
    let generation: Int?
    let uploads: [ContributionUpload]?
}
struct ContributionUpload: Decodable {
    let file: String
    let bytes: Int
    let sha256: String
    let url: URL
    let headers: [String: String]
}

extension SharedLibrary {
    func contribution(_ path: String, body: Data? = nil) async throws -> Contribution {
        try JSONDecoder().decode(Contribution.self, from: await api(path, body: body))
    }
    func upload(_ item: ContributionUpload, from directory: URL) async throws {
        let allowed = ["video.mp4"] + ["vocals", "drums", "bass", "guitar", "piano", "shizzle"].map { "stems/\($0).m4a" }
        guard allowed.contains(item.file), item.url.scheme == "https", let host = item.url.host,
              host.hasSuffix(".amazonaws.com"), item.url.user == nil, item.url.password == nil,
              item.headers.keys.allSatisfy({ ["x-amz-checksum-sha256", "Content-Length"].contains($0) }) else {
            throw ProbeError.invalid("Unsupported contribution upload instruction")
        }
        let path = directory.appendingPathComponent(item.file)
        do {
            _ = try Self.validate(MediaDownload(file: item.file, url: item.url, expectedHash: item.sha256, expectedBytes: item.bytes), at: path)
        } catch { throw LibraryError.contributionRejected }
        if let uploadHandler { try await uploadHandler(item, path); return }
        var request = URLRequest(url: item.url)
        request.httpMethod = "PUT"
        request.allHTTPHeaderFields = item.headers
        // Use an ephemeral session with no Shizzle Authorization header/cookie.
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 1800
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (_, response) = try await session.upload(for: request, fromFile: path)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw ProbeError.invalid("Upload interrupted; publication will retry")
            }
        } catch {
            throw ProbeError.invalid("Upload interrupted; publication will retry")
        }
    }
}

/// Runs while the app is open; durable receipts resume on the next launch.
/// Local processing has its own worker and lock and never waits for this queue.
@MainActor
final class PublicationQueue {
    let library: SharedLibrary
    let root: URL
    var timer: Timer?
    var task: Task<Void, Never>?
    var onPublished: () -> Void = {}
    var authenticated = false
    init(library: SharedLibrary, root: URL) { self.library = library; self.root = root }
    func start() {
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    func signInChanged() { authenticated = true; tick() }
    func read(_ file: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: file), let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return value
    }
    func write(_ job: URL, _ value: [String: Any]) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: job.appendingPathComponent("publication.json"), options: .atomic)
    }
    func tick() {
        guard task == nil else { return }
        let jobs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        guard let job = jobs.sorted(by: { $0.path < $1.path }).first(where: {
            let state = read($0.appendingPathComponent("job.json"))
            let receipt = read($0.appendingPathComponent("publication.json"))
            let phase = receipt["status"] as? String ?? "pending"
            return state["automatic_publication"] as? Bool == true && state["stage"] as? String == "local_ready"
                && !["ready", "failed"].contains(phase)
                && (phase != "sign_in_required" || authenticated)
                && (receipt["retry_at"] as? Double ?? 0) <= Date().timeIntervalSince1970
        }) else { return }
        task = Task { [weak self] in
            guard let self else { return }
            defer { self.task = nil }
            // Cross-instance lock, distinct from local separation's worker.lock.
            let fd = Darwin.open(job.appendingPathComponent("publication.lock").path, O_CREAT | O_RDWR, 0o600)
            guard fd >= 0 else { return }
            defer { Darwin.close(fd) }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return }
            defer { flock(fd, LOCK_UN) }
            var receipt = read(job.appendingPathComponent("publication.json"))
            do {
                let delivery = job.appendingPathComponent("delivery")
                let manifest = try Data(contentsOf: delivery.appendingPathComponent("manifest.json"))
                var result: Contribution
                if let id = receipt["importId"] as? String, UUID(uuidString: id) != nil {
                    result = try await library.contribution("api/imports/\(id)")
                } else {
                    result = try await library.contribution("api/imports", body: manifest)
                    receipt["importId"] = result.importId
                    try write(job, receipt)
                }
                guard UUID(uuidString: result.importId) != nil else { throw ProbeError.invalid("Invalid import identifier") }
                let path = "api/imports/\(result.importId)"
                if result.status == "uploading" {
                    receipt["status"] = "uploading"; receipt["message"] = "Ready on this Mac · uploading to shared library"
                    try write(job, receipt)
                    result = try await library.contribution(path + "/uploads", body: Data("{}".utf8))
                    for upload in result.uploads ?? [] { try await library.upload(upload, from: delivery) }
                    result = try await library.contribution(path + "/finalize", body: Data("{}".utf8))
                }
                receipt["status"] = result.status
                receipt["errorCode"] = result.errorCode
                receipt["attempt"] = 0
                receipt["retry_at"] = Date().timeIntervalSince1970 + 5
                if result.status == "ready", let id = result.trackId, let generation = result.generation {
                    // Canonical manifest readback proves registration; verified local
                    // files are adopted by the cache instead of fetched from the CDN.
                    _ = try await library.package(trackID: id, localCandidate: delivery, progress: { _ in })
                    receipt["trackId"] = id; receipt["generation"] = generation
                    receipt["message"] = "Available in shared library · saved on this Mac"
                    onPublished()
                } else if result.status == "failed" {
                    receipt["message"] = "Ready on this Mac · publication needs attention (\(result.errorCode ?? "validation failed"))"
                } else {
                    receipt["message"] = "Ready on this Mac · shared library is \(result.status)"
                }
                try write(job, receipt)
            } catch LibraryError.contributionRejected {
                receipt["status"] = "failed"
                receipt["message"] = "Ready on this Mac · server rejected the completed manifest; publication needs attention"
                try? write(job, receipt)
            } catch LibraryError.signInRequired {
                authenticated = false
                receipt["status"] = "sign_in_required"
                receipt["message"] = "Ready on this Mac · sign in through Library to publish"
                try? write(job, receipt)
            } catch {
                let attempt = min(8, (receipt["attempt"] as? Int ?? 0) + 1)
                receipt["attempt"] = attempt
                receipt["status"] = "retrying"
                receipt["retry_at"] = Date().timeIntervalSince1970 + min(300, pow(2, Double(attempt)))
                receipt["message"] = "Ready on this Mac · publication pending; will retry automatically"
                try? write(job, receipt)
            }
        }
    }
}
