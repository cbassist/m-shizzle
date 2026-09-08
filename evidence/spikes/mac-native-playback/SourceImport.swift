import AppKit
import UniformTypeIdentifiers
import Darwin

@MainActor
final class SourceDropView: NSView {
    var receive: (URL) -> Void = { _ in }
    override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { fatalError() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], urls.count == 1 else { return false }
        receive(urls[0]); return true
    }
}

@MainActor
final class SourceImportController: NSObject, NSTextFieldDelegate {
    var onReady: (URL) -> Void = { _ in }
    let source = NSTextField()
    let title = NSTextField()
    let artist = NSTextField()
    let notice = StudioStyle.label("Drop a video or paste one YouTube link.", size: 13, color: StudioStyle.muted)
    let history = NSPopUpButton()
    let detail = NSTextField(wrappingLabelWithString: "")
    let start = NSButton(title: "Process on this Mac", target: nil, action: nil)
    let publish = NSButton(title: "Publish finished result", target: nil, action: nil)
    let play = NSButton(title: "Load local result", target: nil, action: nil)
    var panel: NSPanel?
    var file: URL?
    var timer: Timer?
    var jobs: [URL] = []
    var processes: [Process] = []
    var selectedJob: URL?
    let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Shizzle/imports")

    func show(on window: NSWindow) {
        if panel == nil { build() }
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        window.beginSheet(panel!)
    }
    func build() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 580, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Add source"; panel.isReleasedWhenClosed = false; self.panel = panel
        let drop = SourceDropView(); StudioStyle.surface(drop)
        drop.receive = { [weak self] url in self?.select(url) }
        let choose = NSButton(title: "Drop video here · or choose a file", target: self, action: #selector(chooseFile)); StudioStyle.decorate(choose, symbol: "tray.and.arrow.down")
        StudioStyle.pin(choose, to: drop, inset: 20)
        source.placeholderString = "https://www.youtube.com/watch?v=…"; source.setAccessibilityLabel("YouTube link")
        source.delegate = self
        source.target = self; source.action = #selector(useLink)
        title.placeholderString = "Song title"; title.setAccessibilityLabel("Song title")
        artist.placeholderString = "Artist"; artist.setAccessibilityLabel("Artist")
        let useURL = NSButton(title: "Use link", target: self, action: #selector(useLink))
        let urlRow = StudioStyle.stack([source, useURL]); source.setContentHuggingPriority(.defaultLow, for: .horizontal)
        history.target = self; history.action = #selector(selectJob); history.setAccessibilityLabel("Local import jobs")
        start.target = self; start.action = #selector(submit); StudioStyle.decorate(start, symbol: "sparkles", prominent: true)
        play.target = self; play.action = #selector(playResult); StudioStyle.decorate(play, symbol: "play.fill")
        publish.target = self; publish.action = #selector(publishResult)
        let close = NSButton(title: "Done", target: self, action: #selector(close))
        let inbox = NSButton(title: "Source inbox", target: self, action: #selector(openInbox))
        let footer = StudioStyle.stack([inbox, NSView(), publish, play, close])
        detail.font = .systemFont(ofSize: 12); detail.textColor = StudioStyle.muted
        let root = StudioStyle.stack([StudioStyle.label("Add to your stage", size: 26, weight: .bold), notice, drop, urlRow, title, artist, start, StudioStyle.label("LOCAL JOBS", size: 10, weight: .bold), history, detail, footer], vertical: true, spacing: 14)
        StudioStyle.pin(root, to: panel.contentView!, inset: 24)
        for row in [notice, drop, urlRow, title, artist, history, detail, footer] { StudioStyle.fillWidth(row, in: root) }
        detail.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
    }
    func select(_ url: URL) {
        guard let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType, type.conforms(to: .movie) else { notice.stringValue = "Choose a video file such as MP4, MOV or MKV."; return }
        file = url; source.stringValue = ""; notice.stringValue = url.lastPathComponent
        title.stringValue = url.deletingPathExtension().lastPathComponent
    }
    @objc func chooseFile() {
        let picker = NSOpenPanel(); picker.allowedContentTypes = [.movie]; picker.allowsMultipleSelection = false
        picker.beginSheetModal(for: panel!) { [weak self] response in if response == .OK, let url = picker.url { self?.select(url) } }
    }
    func controlTextDidChange(_ notification: Notification) {
        if notification.object as? NSTextField === source { useLink() }
    }
    @objc func useLink() { file = nil; notice.stringValue = "YouTube link selected · add title and artist, then process." }
    static func canonicalYouTube(_ input: String) -> String? {
        guard let url = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)), ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil,
              let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/")
        let id: String?
        if host == "youtu.be", parts.count == 1 { id = String(parts[0]) }
        else if ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"].contains(host) {
            if url.path == "/watch" { id = url.queryItems?.first(where: { $0.name == "v" })?.value }
            else if parts.count == 2, ["shorts", "embed", "live"].contains(String(parts[0])) { id = String(parts[1]) }
            else { id = nil }
        } else { id = nil }
        guard let id, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
        return "https://www.youtube.com/watch?v=" + id
    }
    @objc func submit() {
        let name = title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let performer = artist.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !performer.isEmpty, name.count <= 256, performer.count <= 256 else { notice.stringValue = "Add a title and artist first."; return }
        let link = source.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = Self.canonicalYouTube(link)
        guard file != nil || url != nil else { notice.stringValue = "Drop a video or paste a valid YouTube video link."; return }
        do {
            guard let reference = Bundle.main.url(forResource: "repository-path", withExtension: "txt") else { throw CocoaError(.fileNoSuchFile) }
            let repo = try String(contentsOf: reference, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            let job = directory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: job, withIntermediateDirectories: true)
            var state: [String: Any] = ["automatic_publication": true, "title": name, "artist": performer, "stage": "queued", "message": "Waiting for the Mac worker", "created_at": Date().timeIntervalSince1970]
            if let file { state["file"] = file.path } else { state["url"] = url }
            let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = [repo + "/evidence/spikes/mac-native-playback/import_job.py", job.path]
            process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
            try JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted]).write(to: job.appendingPathComponent("job.json"), options: .atomic)
            do { try process.run() } catch {
                state["stage"] = "failed"; state["message"] = "Could not launch the Mac worker."
                try JSONSerialization.data(withJSONObject: state).write(to: job.appendingPathComponent("job.json"), options: .atomic)
                throw error
            }
            processes.append(process); selectedJob = job
            notice.stringValue = "Import queued. You can close this dialog and keep playing."
            file = nil; source.stringValue = ""; title.stringValue = ""; artist.stringValue = ""
            refresh()
        } catch { notice.stringValue = "Could not start local import. Check the Mac player setup." }
    }
    func state(_ job: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: job.appendingPathComponent("job.json")), let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return value
    }
    func refresh() {
        processes.removeAll { !$0.isRunning }
        jobs = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []).filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("job.json").path) }.sorted { (state($0)["created_at"] as? Double ?? 0) > (state($1)["created_at"] as? Double ?? 0) }
        history.removeAllItems()
        let stages = ["queued": "Waiting", "copying": "Copying video", "downloading": "Downloading", "splitting": "Separating stems", "verifying": "Preparing playback", "local_ready": "Ready on this Mac", "failed": "Needs attention"]
        for job in jobs { let value = state(job); let phase = value["stage"] as? String ?? ""; history.addItem(withTitle: "\(value["title"] as? String ?? "Import") · \(stages[phase] ?? "Unknown")") }
        if let selectedJob, let index = jobs.firstIndex(of: selectedJob) { history.selectItem(at: index) }
        else { selectedJob = jobs.first }
        updateDetail()
    }
    @objc func selectJob() { if jobs.indices.contains(history.indexOfSelectedItem) { selectedJob = jobs[history.indexOfSelectedItem] }; updateDetail() }
    func updateDetail() {
        let value = selectedJob.map(state) ?? [:]
        let phase = value["stage"] as? String ?? ""
        let workerGone = (value["worker_pid"] as? Int32).map { kill($0, 0) == -1 && errno == ESRCH } ?? false
        let active = ["queued", "copying", "downloading", "splitting", "verifying"].contains(phase)
        detail.stringValue = active && workerGone ? "Import interrupted. The source and any completed work are retained on this Mac. Submit again to start a fresh attempt." : value["message"] as? String ?? "Finished songs stay on this Mac and new imports publish automatically."
        if phase == "local_ready", let job = selectedJob,
           let data = try? Data(contentsOf: job.appendingPathComponent("publication.json")),
           let publication = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let message = publication["message"] as? String { detail.stringValue = message }
        play.isEnabled = value["stage"] as? String == "local_ready"
        publish.isEnabled = play.isEnabled && value["automatic_publication"] as? Bool != true
    }
    @objc func publishResult() {
        guard let job = selectedJob else { return }
        var value = state(job)
        guard value["stage"] as? String == "local_ready" else { return }
        value["automatic_publication"] = true
        do {
            try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted])
                .write(to: job.appendingPathComponent("job.json"), options: .atomic)
            detail.stringValue = "Finished result queued for shared publication."
            publish.isEnabled = false
        } catch { detail.stringValue = "Could not queue publication. The local result is retained." }
    }
    @objc func playResult() {
        guard let job = selectedJob, state(job)["stage"] as? String == "local_ready" else { return }
        onReady(job.appendingPathComponent("delivery/manifest.json")); close()
    }
    @objc func openInbox() { NSWorkspace.shared.open(URL(string: "http://127.0.0.1:8766/")!) }
    @objc func close() { timer?.invalidate(); timer = nil; if let panel { panel.sheetParent?.endSheet(panel); panel.orderOut(nil) } }
}
