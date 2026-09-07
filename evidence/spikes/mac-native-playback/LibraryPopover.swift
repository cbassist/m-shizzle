import AppKit

@MainActor
final class LibraryPopover: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    let library: SharedLibrary
    let popover = NSPopover()
    let search = NSSearchField()
    let table = NSTableView()
    let message = NSTextField(labelWithString: "Loading the shared library…")
    let sort = NSPopUpButton()
    let openButton = NSButton(title: "Load selected track", target: nil, action: nil)
    var tracks: [LibraryTrack] = []
    var visible: [LibraryTrack] = []
    var onSelect: (LibraryTrack) -> Void = { _ in }
    var onSignIn: () -> Void = {}
    var task: Task<Void, Never>?

    init(library: SharedLibrary) {
        self.library = library
        super.init(nibName: nil, bundle: nil)
        popover.behavior = .transient
        popover.contentViewController = self
        popover.contentSize = NSSize(width: 520, height: 620)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 620))
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        NSLayoutConstraint.activate([root.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor), root.topAnchor.constraint(equalTo: view.topAnchor),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        let title = NSTextField(labelWithString: "Shared library")
        title.font = .boldSystemFont(ofSize: 22)
        root.addArrangedSubview(NSStackView(views: [title,
            NSButton(title: "Refresh", target: self, action: #selector(refresh))]))
        root.addArrangedSubview(message)
        search.placeholderString = "Search title or artist"
        search.setAccessibilityLabel("Search shared library")
        search.delegate = self
        root.addArrangedSubview(search)
        search.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32).isActive = true
        sort.addItems(withTitles: ["Recently added", "Title", "Artist"])
        sort.target = self
        sort.action = #selector(filter)
        root.addArrangedSubview(sort)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("track"))
        column.width = 470
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 48
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(selectTrack)
        table.setAccessibilityLabel("Shared library tracks")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        root.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo: search.widthAnchor).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true
        openButton.target = self
        openButton.action = #selector(selectTrack)
        openButton.keyEquivalent = "\r"
        openButton.isEnabled = false
        root.addArrangedSubview(openButton)
    }

    func show(from sender: NSView) {
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
        refresh()
    }

    @objc func refresh() {
        task?.cancel()
        message.stringValue = "Loading from shizzle.systems…"
        task = Task {
            do {
                let result = try await library.tracks()
                try Task.checkCancellation()
                tracks = result
                filter()
            } catch is CancellationError { }
            catch LibraryError.signInRequired {
                message.stringValue = "Sign in with the website passcode."
                signIn()
            } catch { message.stringValue = "Could not load the library. Press Refresh to retry." }
        }
    }

    private func signIn() {
        let alert = NSAlert()
        alert.messageText = "Sign in to Shizzle"
        alert.informativeText = "Use the same passcode as shizzle.systems."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
        alert.accessoryView = field
        alert.addButton(withTitle: "Sign in")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let passcode = field.stringValue
        field.stringValue = ""
        task = Task {
            do {
                try await library.signIn(passcode: passcode)
                onSignIn()
                refresh()
            } catch { message.stringValue = "Sign-in failed. Press Refresh to try again." }
        }
    }

    func controlTextDidChange(_ notification: Notification) { filter() }
    @objc func filter() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        visible = tracks.filter { query.isEmpty || ($0.title + " " + $0.artist)
            .range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        if sort.indexOfSelectedItem > 0 {
            let byArtist = sort.indexOfSelectedItem == 2
            visible.sort { (byArtist ? $0.artist + $0.title : $0.title)
                .localizedStandardCompare(byArtist ? $1.artist + $1.title : $1.title) == .orderedAscending }
        }
        message.stringValue = "\(visible.count) of \(tracks.count) tracks · shizzle.systems"
        table.reloadData()
        openButton.isEnabled = visible.indices.contains(table.selectedRow)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        openButton.isEnabled = visible.indices.contains(table.selectedRow)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { visible.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let track = visible[row]
        let label = NSTextField(wrappingLabelWithString: "\(track.title)\n\(track.artist) · \(Int(track.duration) / 60):\(String(format: "%02d", Int(track.duration) % 60))")
        label.font = .systemFont(ofSize: 13)
        return label
    }

    @objc func selectTrack() {
        guard visible.indices.contains(table.selectedRow) else { return }
        let track = visible[table.selectedRow]
        popover.performClose(nil)
        onSelect(track)
    }
}
