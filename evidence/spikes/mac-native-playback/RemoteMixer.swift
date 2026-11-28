import Foundation

// The existing website /remote page is the controller. This Mac joins the
// existing authenticated relay as a player; no LAN listener or new room.
@MainActor
final class RemoteMixer {
    let library: SharedLibrary
    var snapshot: () -> [String: Any] = { [:] }
    var apply: ([String: Any]) -> Bool = { _ in false }
    var status: (String) -> Void = { _ in }
    private var socket: URLSessionWebSocketTask?
    private var connectionTask: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?

    init(library: SharedLibrary) { self.library = library }

    func start() {
        stop()
        connectionTask = Task { [weak self] in
            guard let self else { return }
            var delay = 1
            while !Task.isCancelled {
                let connection = await library.remoteSocket()
                socket = connection
                connection.resume()
                do {
                    try await sendSnapshot(connection)
                    status("iPad mixer connected · shizzle.systems/remote")
                    delay = 1
                    while !Task.isCancelled {
                        let message = try await connection.receive()
                        let data: Data
                        switch message {
                        case .string(let text): data = Data(text.utf8)
                        case .data(let bytes): data = bytes
                        @unknown default: continue
                        }
                        guard data.count <= 4096,
                              let command = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                        else { continue }
                        if command["type"] as? String == "sync-request" {
                            try await sendSnapshot(connection)
                        } else if apply(command) { publish() }
                    }
                } catch {
                    if Task.isCancelled { break }
                    if connection.closeCode.rawValue == 4401 {
                        status("iPad mixer needs sign-in. Open Library to sign in.")
                        break
                    }
                    status("iPad mixer reconnecting… Local playback is available.")
                }
                connection.cancel(with: .goingAway, reason: nil)
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, 8)
            }
        }
    }

    private func sendSnapshot(_ connection: URLSessionWebSocketTask) async throws {
        let data = try JSONSerialization.data(withJSONObject: snapshot())
        try await connection.send(.string(String(decoding: data, as: UTF8.self)))
    }

    func publish() {
        guard publishTask == nil else { return }
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard let self, !Task.isCancelled else { return }
            if let socket { try? await sendSnapshot(socket) }
            publishTask = nil
        }
    }

    func stop() {
        connectionTask?.cancel()
        connectionTask = nil
        publishTask?.cancel()
        publishTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }
}
