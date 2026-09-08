import AppKit

/// Displays server observations only. Visibility owns polling; a failed refresh
/// preserves the last successful snapshot with an explicit stale indication.
@MainActor
final class WorkflowDashboardViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    let library: SharedLibrary
    var onSignInRequired: (() -> Void)?
    var onLocalImports: (() -> Void)?
    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var eventsTask: Task<Void, Never>?
    private var generation = 0
    private var eventGeneration = 0
    private var selectedJobID: String?
    private var reloading = false
    private var jobs: [PipelineJob] = []
    private var events: [PipelineEvent] = []
    private let table = NSTableView()
    private let timeline = NSTextView()
    private let status = StudioStyle.label("Loading workflow…", size: 11, color: StudioStyle.muted)
    private let detailTitle = StudioStyle.label("Select a job", size: 16, weight: .semibold)
    private let detailStage = StudioStyle.label("See where your music is in the process.", size: 12, color: StudioStyle.muted)
    private let detailStatus = StudioStyle.label("", size: 11, color: StudioStyle.muted)
    private let signInButton = NSButton(title: "Sign in", target: nil, action: nil)
    private let metrics = (0..<3).map { _ in StudioStyle.label("—", size: 26, weight: .bold, color: StudioStyle.accent) }
    private let stageNames = ["pending": "Waiting", "downloading": "Acquiring source", "dispatched": "Waiting for worker", "splitting": "Separating stems", "verifying": "Validating package", "publishing": "Publishing playback", "ready": "Published", "failed": "Failed"]

    init(library: SharedLibrary) { self.library = library; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("Workflow requires a shared catalog") }
    override func loadView() {
        view = NSView()
        let refresh = NSButton(title: "Refresh", target: self, action: #selector(manualRefresh)); StudioStyle.decorate(refresh, symbol: "arrow.clockwise")
        signInButton.target = self; signInButton.action = #selector(signIn); signInButton.isHidden = true; StudioStyle.decorate(signInButton)
        let local = NSButton(title: "Local imports", target: self, action: #selector(openLocalImports)); StudioStyle.decorate(local, symbol: "desktopcomputer")
        let header = StudioStyle.stack([StudioStyle.label("Shared pipeline", size: 22, weight: .semibold), NSView(), status, signInButton, local, refresh])
        let summary = StudioStyle.stack([], spacing: 12); summary.distribution = .fillEqually
        for (index, title) in ["IN PROGRESS", "PUBLISHED", "NEEDS ATTENTION"].enumerated() {
            let card = StudioStyle.stack([metrics[index], StudioStyle.label(title, size: 10, weight: .medium, color: StudioStyle.muted)], vertical: true, spacing: 7)
            card.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18); StudioStyle.surface(card); summary.addArrangedSubview(card)
        }
        let route = StudioStyle.label("SOURCE   →   SEPARATION   →   VALIDATION & DELIVERY   →   LIBRARY", size: 10, weight: .semibold, color: StudioStyle.muted)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("job")); column.width = 350; column.minWidth = 230
        table.addTableColumn(column); table.headerView = nil; table.rowHeight = 64
        table.backgroundColor = StudioStyle.background; table.style = .fullWidth
        table.delegate = self; table.dataSource = self; table.allowsMultipleSelection = false
        table.setAccessibilityLabel("Workflow jobs. Use arrow keys to inspect a job.")
        let listScroll = NSScrollView(); listScroll.documentView = table; listScroll.hasVerticalScroller = true; listScroll.drawsBackground = false
        timeline.isEditable = false; timeline.isSelectable = true
        timeline.font = .systemFont(ofSize: 12); timeline.textColor = StudioStyle.muted; timeline.backgroundColor = StudioStyle.panel
        timeline.textContainerInset = NSSize(width: 12, height: 12)
        timeline.isVerticallyResizable = true; timeline.isHorizontallyResizable = false
        timeline.autoresizingMask = [.width]; timeline.textContainer?.widthTracksTextView = true
        timeline.setAccessibilityLabel("Selected job event history")
        let history = NSScrollView(); history.documentView = timeline; history.hasVerticalScroller = true; history.drawsBackground = false
        let detail = StudioStyle.stack([detailTitle, detailStage, detailStatus, history], vertical: true, spacing: 10)
        detail.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18); StudioStyle.surface(detail)
        StudioStyle.fillWidth(history, in: detail); history.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
        let body = StudioStyle.stack([listScroll, detail], spacing: 16)
        body.alignment = .top
        listScroll.widthAnchor.constraint(equalTo: body.widthAnchor, multiplier: 0.43).isActive = true
        detail.heightAnchor.constraint(equalTo: listScroll.heightAnchor).isActive = true
        body.heightAnchor.constraint(equalTo: listScroll.heightAnchor).isActive = true
        let root = StudioStyle.stack([header, summary, route, body], vertical: true, spacing: 18)
        StudioStyle.pin(root, to: view, inset: 26)
        for row in [header, summary, body] { StudioStyle.fillWidth(row, in: root) }
        body.heightAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true
        table.nextKeyView = timeline
    }
    func start() {
        guard timer == nil else { return }
        generation += 1
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        refresh()
    }
    func stop() {
        generation += 1; eventGeneration += 1
        timer?.invalidate(); timer = nil
        refreshTask?.cancel(); refreshTask = nil; eventsTask?.cancel(); eventsTask = nil
    }
    @objc private func openLocalImports() { onLocalImports?() }
    @objc private func manualRefresh() { refresh() }
    @objc private func signIn() { onSignInRequired?() }
    private func refresh() {
        guard refreshTask == nil, timer != nil else { return }
        let revision = generation
        refreshTask = Task { [weak self] in
            guard let self else { return }
            defer { if generation == revision { refreshTask = nil } }
            do {
                let page = try await library.jobs(limit: 200)
                try Task.checkCancellation(); guard generation == revision else { return }
                jobs = page.jobs
                metrics[0].stringValue = "\(jobs.filter { !["ready", "failed"].contains($0.status) }.count)"
                metrics[1].stringValue = "\(jobs.filter { $0.status == "ready" }.count)"
                metrics[2].stringValue = "\(jobs.filter { $0.status == "failed" }.count)"
                reloading = true; table.reloadData()
                if let id = selectedJobID, let row = jobs.firstIndex(where: { $0.jobId == id }) { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
                else { selectedJobID = nil; eventGeneration += 1; eventsTask?.cancel(); eventsTask = nil; events = []; detailStatus.stringValue = ""; table.deselectAll(nil); detailTitle.stringValue = "Select a job"; detailStage.stringValue = "See where your music is in the process."; timeline.string = "" }
                reloading = false
                let formatter = DateFormatter(); formatter.timeStyle = .medium
                status.stringValue = "\(jobs.count) of \(page.total) jobs · updated \(formatter.string(from: Date()))"
                signInButton.isHidden = true
                if let id = selectedJobID, let job = jobs.first(where: { $0.jobId == id }) { showDetails(job, refreshOnly: true) }
                if jobs.isEmpty { detailStage.stringValue = "No jobs have been reported by the server yet." }
            } catch is CancellationError { }
            catch LibraryError.signInRequired { status.stringValue = "Sign in to view workflow"; signInButton.isHidden = false }
            catch { status.stringValue = jobs.isEmpty ? "Unable to load · try Refresh" : "Last snapshot · refresh failed" }
        }
    }
    private func showDetails(_ job: PipelineJob, refreshOnly: Bool = false) {
        let changed = selectedJobID != job.jobId
        selectedJobID = job.jobId
        detailTitle.stringValue = job.title?.isEmpty == false ? job.title! : "Source acquisition"
        detailStage.stringValue = stageNames[job.status] ?? job.status.capitalized
        if let phase = job.workerPhase { detailStage.stringValue += " · \(phase)" }
        if refreshOnly && eventsTask != nil { return }
        eventsTask?.cancel(); eventGeneration += 1; let revision = eventGeneration
        if changed { events = []; timeline.string = "" }
        if changed || events.isEmpty { detailStatus.stringValue = "Updating event history…" }
        eventsTask = Task { [weak self] in
            guard let self else { return }
            defer { if revision == eventGeneration { eventsTask = nil } }
            do {
                let loaded = try await library.jobEvents(jobID: job.jobId)
                try Task.checkCancellation(); guard selectedJobID == job.jobId, revision == eventGeneration, timer != nil else { return }
                events = loaded
                var lines = ["\(job.artist)".trimmingCharacters(in: .whitespaces), "Attempt \(job.attempt)"]
                if let message = job.message { lines.append(message) }
                if let error = job.errorCode { lines.append("Error: \(error)") }
                if let heartbeat = job.workerHeartbeatAt { lines.append("Worker heartbeat: \(Self.time(heartbeat))") }
                if let track = job.trackId { lines.append("Library track: \(track)") }
                lines.append("")
                for event in loaded {
                    lines.append("\(Self.time(event.createdAt))   \(event.event.replacingOccurrences(of: "_", with: " "))")
                    // Display an allowlist of event summary fields. Do not
                    // dump arbitrary details containing media URLs or job inputs.
                    for key in ["from", "to", "stage", "phase", "error_code", "attempt", "duration_s"] {
                        if let detail = event.detail?[key] { lines.append("    \(key.replacingOccurrences(of: "_", with: " ")): \(detail)") }
                    }
                    lines.append("")
                }
                let text = lines.joined(separator: "\n")
                if timeline.string != text { timeline.string = text }
                detailStatus.stringValue = loaded.isEmpty ? "No events recorded yet" : "\(loaded.count) recorded events"
            } catch is CancellationError { }
            catch { if revision == eventGeneration { detailStatus.stringValue = "History refresh failed · last snapshot retained" } }
        }
    }
    private static func time(_ value: String) -> String {
        let parser = ISO8601DateFormatter(); parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        guard let date else { return value }
        let format = DateFormatter(); format.dateStyle = .short; format.timeStyle = .medium
        return format.string(from: date)
    }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { StudioTableRow() }
    func numberOfRows(in tableView: NSTableView) -> Int { jobs.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let job = jobs[row]
        let title = StudioStyle.label(job.title?.isEmpty == false ? job.title! : "Source acquisition", size: 13, weight: .medium)
        let stage = StudioStyle.label(stageNames[job.status] ?? job.status.capitalized, size: 11, color: job.status == "failed" ? .systemOrange : StudioStyle.accent)
        return StudioStyle.stack([title, stage], vertical: true, spacing: 6)
    }
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !reloading, jobs.indices.contains(table.selectedRow) else { return }
        showDetails(jobs[table.selectedRow])
    }
}
