import CryptoKit
import Foundation

struct LibraryTrack: Codable {
    let id: String
    let title: String
    let artist: String
    let duration: Double
}

struct LibraryPage: Decodable { let tracks: [LibraryTrack] }
enum LibraryError: Error { case signInRequired, contributionRejected }

struct PipelineJob: Decodable {
    let jobId: String
    let status: String
    let sourceType: String
    let title: String?
    let artist: String
    let attempt: Int
    let error: String?
    let errorCode: String?
    let message: String?
    let stageTimings: [String: PipelineJSONValue]?
    let workerPhase: String?
    let workerHeartbeatAt: String?
    let trackId: String?
    let createdAt: String?
    let updatedAt: String?
}

struct PipelineJobPage: Decodable {
    let jobs: [PipelineJob]
    let total: Int
    let limit: Int
    let offset: Int
}

enum PipelineJSONValue: Codable, CustomStringConvertible {
    case string(String), number(Double), bool(Bool), object([String: PipelineJSONValue]), array([PipelineJSONValue]), null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode([String: PipelineJSONValue].self) { self = .object(value) }
        else { self = .array(try container.decode([PipelineJSONValue].self)) }
    }

    var description: String {
        switch self { case .string(let value): return value; case .number(let value): return String(value); case .bool(let value): return String(value); case .object(let value): return value.map { "\($0)=\($1)" }.sorted().joined(separator: ", "); case .array(let value): return value.map(\.description).joined(separator: ", "); case .null: return "null" }
    }
}

struct PipelineEvent: Decodable {
    let event: String
    let detail: [String: PipelineJSONValue]?
    let createdAt: String
}

struct PipelineEventPage: Decodable { let events: [PipelineEvent] }

struct MediaDownload {
    let file: String
    let url: URL
    let expectedHash: String?
    let expectedBytes: Int?
}

actor SharedLibrary {
    static let origin = URL(string: "https://shizzle.systems")!
    let network: URLSession
    private var token: String?
    let cache: URL
    let apiLoader: (@Sendable (String, Data?) async throws -> Data)?
    let uploadHandler: (@Sendable (ContributionUpload, URL) async throws -> Void)?
    let manifestLoader: (@Sendable (String) async throws -> Data)?
    let mediaDownloader: (@Sendable (URL) async throws -> (URL, URLResponse))?

    init(configuration: URLSessionConfiguration = .ephemeral, cacheURL: URL? = nil,
         apiLoader: (@Sendable (String, Data?) async throws -> Data)? = nil,
         uploadHandler: (@Sendable (ContributionUpload, URL) async throws -> Void)? = nil,
         manifestLoader: (@Sendable (String) async throws -> Data)? = nil,
         mediaDownloader: (@Sendable (URL) async throws -> (URL, URLResponse))? = nil) {
        self.apiLoader = apiLoader
        self.uploadHandler = uploadHandler
        self.manifestLoader = manifestLoader
        self.mediaDownloader = mediaDownloader
        let config = configuration
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 600
        network = URLSession(configuration: config)
        cache = cacheURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shizzle/player/tracks", isDirectory: true)
    }

    func api(_ path: String, body: Data? = nil, queryItems: [URLQueryItem] = []) async throws -> Data {
        if let apiLoader { return try await apiLoader(path, body) }
        var components = URLComponents(url: Self.origin.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        var request = URLRequest(url: components.url!)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await network.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw ProbeError.invalid("Library response is unavailable") }
            if response.statusCode == 401 { throw LibraryError.signInRequired }
            if path.hasPrefix("api/imports"), [413, 422].contains(response.statusCode) { throw LibraryError.contributionRejected }
            guard response.statusCode == 200 else { throw ProbeError.invalid("Library request failed (HTTP \(response.statusCode))") }
            guard data.count <= 4 * 1024 * 1024 else { throw ProbeError.invalid("Library response is too large") }
            return data
        } catch is URLError {
            try Task.checkCancellation()
            // Network errors may contain signed URLs. Show only a fixed message.
            throw ProbeError.invalid("Could not reach the shared library. Try again.")
        }
    }

    func signIn(passcode: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["passcode": passcode])
        let response = try await api("api/auth", body: body)
        guard let value = try JSONSerialization.jsonObject(with: response) as? [String: Any],
              let token = value["token"] as? String else { throw ProbeError.invalid("Sign-in did not return a device token") }
        self.token = token // Memory only; the URLSession owns the same-origin session cookie.
    }

    func tracks() async throws -> [LibraryTrack] {
        try JSONDecoder().decode(LibraryPage.self, from: await api("api/library")).tracks
    }

    /// Read-only pipeline history. The native dashboard never submits jobs.
    func jobs(limit: Int = 50, offset: Int = 0) async throws -> PipelineJobPage {
        let boundedLimit = min(max(limit, 1), 200)
        let boundedOffset = max(offset, 0)
        let query = [URLQueryItem(name: "limit", value: String(boundedLimit)), URLQueryItem(name: "offset", value: String(boundedOffset))]
        return try JSONDecoder().decode(PipelineJobPage.self, from: await api("api/jobs", queryItems: query))
    }

    /// Read-only append-only event history for a selected job.
    func jobEvents(jobID: String) async throws -> [PipelineEvent] {
        // JobResponse emits UUID.hex; the API accepts both hex and dashed UUIDs.
        let isHex = jobID.count == 32 && jobID.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
        guard isHex || UUID(uuidString: jobID) != nil else { throw ProbeError.invalid("Invalid job ID") }
        return try JSONDecoder().decode(PipelineEventPage.self, from: await api("api/jobs/\(jobID)/events")).events
    }

    func remoteSocket() -> URLSessionWebSocketTask {
        var request = URLRequest(url: URL(string: "wss://shizzle.systems/api/remote/ws")!)
        if let token { request.setValue("shizzle_token=\(token)", forHTTPHeaderField: "Cookie") }
        let socket = network.webSocketTask(with: request)
        socket.maximumMessageSize = 4096
        return socket
    }

    static func hash(_ url: URL) throws -> (String, Int) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        var size = 0
        while let bytes = try handle.read(upToCount: 1024 * 1024), !bytes.isEmpty {
            hash.update(data: bytes)
            size += bytes.count
        }
        return (hash.finalize().map { String(format: "%02x", $0) }.joined(), size)
    }

    static func validate(_ item: MediaDownload, at url: URL) throws -> [String: Any] {
        let (hash, size) = try Self.hash(url)
        guard size > 0, size <= 512 * 1024 * 1024 else { throw ProbeError.invalid("Downloaded media size is invalid") }
        if let expected = item.expectedHash, expected.lowercased() != hash {
            throw ProbeError.invalid("Media integrity check failed: \(item.file)")
        }
        if let expected = item.expectedBytes, expected != size {
            throw ProbeError.invalid("Media size check failed: \(item.file)")
        }
        return ["file": item.file, "sha256": hash, "bytes": size,
                "published_hash_verified": item.expectedHash != nil]
    }

    func package(trackID: String, localCandidate: URL? = nil, progress: @MainActor @Sendable (String) -> Void) async throws -> URL {
        guard UUID(uuidString: trackID) != nil else { throw ProbeError.invalid("Invalid library track ID") }
        let data: Data
        if let manifestLoader { data = try await manifestLoader(trackID) }
        else { data = try await api("api/tracks/\(trackID)/manifest") }
        guard var manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let generation = manifest["generation"] as? Int, generation > 0,
              manifest["track_id"] as? String == trackID,
              let video = manifest["video"] as? String,
              var stems = manifest["stems"] as? [[String: Any]], stems.count == 6,
              Set(stems.compactMap { $0["id"] as? String }) == Set(["vocals", "drums", "bass", "guitar", "piano", "shizzle"])
        else { throw ProbeError.invalid("The shared library returned an invalid published package") }
        let integrity = (manifest["integrity"] as? [String: Any])?["objects"] as? [[String: Any]] ?? []
        func download(_ reference: String, file: String) throws -> MediaDownload {
            guard let url = URL(string: reference, relativeTo: Self.origin)?.absoluteURL,
                  url.scheme == "https", let host = url.host,
                  host == Self.origin.host || host.hasSuffix(".cloudfront.net"),
                  url.user == nil, url.password == nil else {
                throw ProbeError.invalid("The library returned an unsupported media address")
            }
            let claim = integrity.first { item in
                guard let originalFile = item["file"] as? String else { return false }
                return url.path.hasSuffix("/" + originalFile)
            }
            return MediaDownload(file: file, url: url,
                expectedHash: claim?["sha256"] as? String, expectedBytes: claim?["bytes"] as? Int)
        }
        var downloads = [try download(video, file: "video.mp4")]
        manifest["video"] = "video.mp4"
        for index in stems.indices {
            guard let id = stems[index]["id"] as? String, let reference = stems[index]["file"] as? String
            else { throw ProbeError.invalid("Missing stem reference") }
            let file = "stems/\(id).m4a"
            downloads.append(try download(reference, file: file))
            stems[index]["file"] = file
        }
        manifest["stems"] = stems
        let localManifest = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        let target = cache.appendingPathComponent(trackID).appendingPathComponent(String(generation))
        let manifestURL = target.appendingPathComponent("manifest.json")
        let previousReceipt = try? Data(contentsOf: target.appendingPathComponent("download-receipt.json"))
        let previous = previousReceipt.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let cachedObjects = previous?["objects"] as? [[String: Any]] ?? []
        // Catalog metadata and expiring access links are not media identity.
        // Reconcile the local manifest after verifying the seven saved files.
        if downloads.allSatisfy({ item in
               guard let recorded = cachedObjects.first(where: { $0["file"] as? String == item.file }),
                     let hash = recorded["sha256"] as? String, let size = recorded["bytes"] as? Int else { return false }
               let expected = MediaDownload(file: item.file, url: item.url,
                   expectedHash: item.expectedHash ?? hash, expectedBytes: item.expectedBytes ?? size)
               return (try? Self.validate(expected, at: target.appendingPathComponent(item.file))) != nil
           }) {
            if (try? Data(contentsOf: manifestURL)) != localManifest {
                try localManifest.write(to: manifestURL, options: .atomic)
            }
            await progress("Ready from this Mac's saved copy")
            return manifestURL
        }
        let staging = cache.appendingPathComponent(".download-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: staging.appendingPathComponent("stems"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        var receipt: [[String: Any]] = []
        for (index, download) in downloads.enumerated() {
            try Task.checkCancellation()
            // A repair reuses intact files; our own contribution also needs no download.
            let candidates = [target, localCandidate].compactMap { $0 }
            if let existing = candidates.first(where: { root in
                let path = root.appendingPathComponent(download.file)
                guard let expected = download.expectedHash, download.expectedBytes != nil else { return false }
                let claim = MediaDownload(file: download.file, url: download.url, expectedHash: expected, expectedBytes: download.expectedBytes)
                return (try? Self.validate(claim, at: path)) != nil
            }) {
                let path = existing.appendingPathComponent(download.file)
                receipt.append(try Self.validate(download, at: path))
                try FileManager.default.copyItem(at: path, to: staging.appendingPathComponent(download.file))
                continue
            }
            await progress("Downloading \(index + 1) of 7: \(download.file)")
            let temporary: URL
            let response: URLResponse
            do {
                if let mediaDownloader { (temporary, response) = try await mediaDownloader(download.url) }
                else { (temporary, response) = try await network.download(from: download.url) }
            }
            catch {
                try Task.checkCancellation()
                throw ProbeError.invalid("Could not download \(download.file). Select the track to retry.")
            }
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw ProbeError.invalid("Download failed for \(download.file). Select the track to refresh its access link.")
            }
            receipt.append(try Self.validate(download, at: temporary))
            try FileManager.default.moveItem(at: temporary, to: staging.appendingPathComponent(download.file))
        }
        try Task.checkCancellation()
        // Only the media references change in the local manifest; unknown fields
        // and the original published metadata remain intact. No signed URLs persist.
        try localManifest.write(to: staging.appendingPathComponent("manifest.json"))
        try JSONSerialization.data(withJSONObject: ["track_id": trackID, "generation": generation,
            "objects": receipt, "downloaded_at": ISO8601DateFormatter().string(from: Date())], options: [.prettyPrinted, .sortedKeys])
            .write(to: staging.appendingPathComponent("download-receipt.json"))
        _ = try Package(staging.appendingPathComponent("manifest.json"))
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: target.path) {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: staging)
        } else {
            try FileManager.default.moveItem(at: staging, to: target)
        }
        await progress("Ready for native playback")
        return manifestURL
    }
}
