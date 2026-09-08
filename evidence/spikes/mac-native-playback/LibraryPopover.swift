import AppKit

@MainActor
final class LibraryTrackTable: NSTableView {
    var onOpen: () -> Void = {}
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { onOpen() }
        else { super.keyDown(with: event) }
    }
}

// The catalog is a full native page. The name is retained for existing callers.
@MainActor
final class LibraryPopover: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    let library: SharedLibrary
    let search = NSSearchField()
    let table = LibraryTrackTable()
    let message = StudioStyle.label("Your shared collection, ready for this Mac.", size: 13, color: StudioStyle.muted)
    let sort = NSPopUpButton()
    let openButton = NSButton(title: "Load selected track", target: nil, action: nil)
    let signInButton = NSButton(title: "Sign in", target: nil, action: nil)
    let count = StudioStyle.label("—", size: 32, weight: .bold)
    var tracks: [LibraryTrack] = []
    var visible: [LibraryTrack] = []
    var onSelect: (LibraryTrack) -> Void = { _ in }
    var onSignIn: () -> Void = {}
    var task: Task<Void, Never>?
    var catalogNotice: String?
    var refreshTimer: Timer?

    func startRefreshing() {
        refresh(); refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }
    func stopRefreshing() { refreshTimer?.invalidate(); refreshTimer = nil }

    init(library: SharedLibrary) { self.library = library; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("Library requires a shared catalog") }

    override func loadView() {
        view = NSView()
        let refresh = NSButton(title: "Refresh", target: self, action: #selector(refresh))
        StudioStyle.decorate(refresh, symbol: "arrow.clockwise")
        let top = StudioStyle.stack([StudioStyle.stack([count, StudioStyle.label("TRACKS IN YOUR LIBRARY", size: 10, weight: .medium, color: StudioStyle.muted)], vertical: true, spacing: 5), NSView(), refresh])
        search.placeholderString = "Search songs or artists"
        search.setAccessibilityLabel("Search shared library")
        search.delegate = self; search.controlSize = .large
        search.setContentHuggingPriority(.defaultLow, for: .horizontal)
        sort.addItems(withTitles: ["Recently added", "Title", "Artist"])
        sort.target = self; sort.action = #selector(filter); sort.setAccessibilityLabel("Sort library")
        let tools = StudioStyle.stack([search, sort], spacing: 12)
        let track = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("track")); track.title = "SONG / ARTIST"; track.width = 330; track.minWidth = 250
        let duration = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("duration")); duration.title = "TIME"; duration.width = 80; duration.minWidth = 65; duration.maxWidth = 100
        table.addTableColumn(track); table.addTableColumn(duration)
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.headerView = NSTableHeaderView()
        table.rowHeight = 65; table.intercellSpacing = NSSize(width: 12, height: 4)
        table.style = .fullWidth; table.backgroundColor = StudioStyle.background
        table.dataSource = self; table.delegate = self
        table.target = self; table.doubleAction = #selector(selectTrack)
        table.onOpen = { [weak self] in self?.selectTrack() }
        table.setAccessibilityLabel("Shared library tracks. Arrow keys select. Return loads.")
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true
        scroll.drawsBackground = false; scroll.autohidesScrollers = true
        openButton.target = self; openButton.action = #selector(selectTrack); openButton.isEnabled = false
        StudioStyle.decorate(openButton, symbol: "arrow.down.circle", prominent: true)
        signInButton.target = self; signInButton.action = #selector(requestSignIn); signInButton.isHidden = true
        StudioStyle.decorate(signInButton, symbol: "person.crop.circle")
        let footer = StudioStyle.stack([StudioStyle.label("↑ ↓  Browse    ↵  Load    ⌘F  Search", size: 11, color: StudioStyle.muted), NSView(), signInButton, openButton])
        let root = StudioStyle.stack([top, message, tools, scroll, footer], vertical: true, spacing: 18)
        StudioStyle.pin(root, to: view, inset: 26)
        for row in [top, tools, scroll, footer] { StudioStyle.fillWidth(row, in: root) }
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        search.nextKeyView = sort; sort.nextKeyView = table; table.nextKeyView = openButton
    }
    func focusSearch() { view.window?.makeFirstResponder(search); search.selectText(nil) }
    @objc func refresh() {
        task?.cancel()
        message.stringValue = "Refreshing the shared catalog…"
        task = Task {
            do {
                let result = try await library.tracks()
                try Task.checkCancellation()
                tracks = result; signInButton.isHidden = true; catalogNotice = nil
                filter()
            } catch is CancellationError { }
            catch LibraryError.signInRequired {
                catalogNotice = "Sign in to refresh the shared library."
                message.stringValue = catalogNotice!
                signInButton.isHidden = false
            } catch { catalogNotice = "Refresh failed · showing last catalog snapshot"; filter() }
        }
    }
    @objc func requestSignIn() {
        let alert = NSAlert()
        alert.messageText = "Sign in to Shizzle"
        alert.informativeText = "Use the same passcode as shizzle.systems."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
        alert.accessoryView = field; alert.addButton(withTitle: "Sign in"); alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let passcode = field.stringValue; field.stringValue = ""
        task?.cancel()
        task = Task {
            do {
                try await library.signIn(passcode: passcode); try Task.checkCancellation()
                onSignIn(); refresh()
            } catch is CancellationError { }
            catch { message.stringValue = "Sign-in failed. Try again."; signInButton.isHidden = false }
        }
    }
    func controlTextDidChange(_ notification: Notification) { filter() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.moveDown(_:)) || commandSelector == #selector(NSResponder.insertNewline(_:)) {
            guard !visible.isEmpty else { return false }
            if table.selectedRow < 0 { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
            view.window?.makeFirstResponder(table)
            return true
        }
        return false
    }
    @objc func filter() {
        let selectedID = visible.indices.contains(table.selectedRow) ? visible[table.selectedRow].id : nil
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        visible = tracks.filter { query.isEmpty || ($0.title + " " + $0.artist).range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        if sort.indexOfSelectedItem > 0 {
            let byArtist = sort.indexOfSelectedItem == 2
            visible.sort { (byArtist ? $0.artist + $0.title : $0.title).localizedStandardCompare(byArtist ? $1.artist + $1.title : $1.title) == .orderedAscending }
        }
        count.stringValue = "\(tracks.count)"
        message.stringValue = visible.isEmpty ? (tracks.isEmpty ? "No published tracks yet. Refresh after your first import completes." : "No songs match that search.") : "\(visible.count) tracks · shared with shizzle.systems · downloaded when you select a song"
        if let catalogNotice { message.stringValue = "\(catalogNotice) · \(visible.count) matching tracks" }
        table.reloadData()
        if let selectedID, let row = visible.firstIndex(where: { $0.id == selectedID }) { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        else { table.deselectAll(nil) }
        openButton.isEnabled = visible.indices.contains(table.selectedRow)
    }
    func tableViewSelectionDidChange(_ notification: Notification) { openButton.isEnabled = visible.indices.contains(table.selectedRow) }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { StudioTableRow() }
    func numberOfRows(in tableView: NSTableView) -> Int { visible.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let track = visible[row]
        if tableColumn?.identifier.rawValue == "duration" {
            let seconds = track.duration.isFinite ? max(0, Int(track.duration)) : 0
            let time = StudioStyle.label("\(seconds / 60):\(String(format: "%02d", seconds % 60))", size: 12, color: StudioStyle.muted)
            time.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            let cell = NSView()
            time.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(time)
            NSLayoutConstraint.activate([time.leadingAnchor.constraint(equalTo: cell.leadingAnchor), time.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
            return cell
        }
        let icon = StudioStyle.icon("music.note", size: 19)
        let tile = NSView(); StudioStyle.surface(tile, color: StudioStyle.panel, radius: 8); StudioStyle.pin(icon, to: tile, inset: 11)
        tile.widthAnchor.constraint(equalToConstant: 42).isActive = true; tile.heightAnchor.constraint(equalToConstant: 42).isActive = true
        let title = StudioStyle.label(track.title, size: 14, weight: .medium)
        let artist = StudioStyle.label(track.artist.isEmpty ? "Unknown artist" : track.artist, size: 11, color: StudioStyle.muted)
        let text = StudioStyle.stack([title, artist], vertical: true, spacing: 5)
        return StudioStyle.stack([tile, text], spacing: 14)
    }
    @objc func selectTrack() {
        guard visible.indices.contains(table.selectedRow) else { return }
        onSelect(visible[table.selectedRow])
    }
}
