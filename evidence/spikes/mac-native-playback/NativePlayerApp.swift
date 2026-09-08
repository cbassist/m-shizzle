import AppKit
import AVFoundation
import AVKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var session: NativeSession?
    let status = StudioStyle.label("Choose a song from the shared library", size: 12, color: StudioStyle.muted)
    let video = AVPlayerView()
    let preview = NSView()
    let root = NSStackView()
    let stemRows = NSStackView()
    let videoScreenMenu = NSPopUpButton()
    let controlsScreenMenu = NSPopUpButton()
    let videoButton = NSButton(title: "Show video full screen", target: nil, action: nil)
    let timeSlider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    let timeLabel = NSTextField(labelWithString: "0:00 / 0:00")
    let masterSlider = NSSlider(value: 0.35, minValue: 0, maxValue: 1, target: nil, action: nil)
    let remoteStatus = NSTextField(labelWithString: "Connecting iPad mixer…")
    let library = SharedLibrary()
    var libraryPopover: LibraryPopover!
    var remote: RemoteMixer!
    var presentation: VideoPresentation!
    var loadTask: Task<Void, Never>?
    var transportTimer: Timer?
    var currentTitle: String?
    let outputMenu = NSPopUpButton()
    let outputStatus = NSTextField(labelWithString: "")
    var outputUID = UserDefaults.standard.string(forKey: "audioOutputUID")
    var outputName = UserDefaults.standard.string(forKey: "audioOutputName") ?? "Selected output"
    var outputReady = false
    var outputTimer: Timer?
    var heldMute: Bool?
    let pageHost = NSView()
    let pageTitle = StudioStyle.label("Now playing", size: 26, weight: .bold)
    let songTitle = StudioStyle.label("Your stage is ready.", size: 23, weight: .bold)
    let artistLabel = StudioStyle.label("Choose a track to get started", size: 14, color: StudioStyle.muted)
    let playbackBadge = StudioStyle.label("NO TRACK", size: 10, weight: .bold, color: StudioStyle.accent)
    let playButton = NSButton(title: "Play", target: nil, action: nil)
    let cacheLabel = StudioStyle.label("Shared catalog · local playback", size: 11, color: StudioStyle.muted)
    let deviceSummary = StudioStyle.label("Output not selected", size: 11, color: StudioStyle.muted)
    let devicesPage = StageStackView()
    var navigation: [StudioNavigationButton] = []
    var pages: [NSView] = []
    var dashboard: WorkflowDashboardViewController!
    var keyMonitor: Any?
    var selectedPage = 0
    var loadRevision = 0
    var loadingPackage = false
    let stage = StageView()
    let stageHeader = NSView()
    var stageTransport: NSView!
    let drawerHost = NSView()
    let mixerPage = StageStackView()
    let welcome = NSStackView()
    var drawer = "none"
    var drawerPinned = false
    var keyboardControlsActive = false
    var hideControlsTask: Task<Void, Never>?
    var closeDrawerTask: Task<Void, Never>?
    var sourceImport: SourceImportController!
    var publicationQueue: PublicationQueue!


    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        buildMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1220, height: 850),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Shizzle"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = StudioStyle.background
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 960, height: 700)
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior.insert(.fullScreenPrimary)
        libraryPopover = LibraryPopover(library: library)
        libraryPopover.onSelect = { [weak self] track in self?.load(track) }
        libraryPopover.onSignIn = { [weak self] in
            self?.remote.start()
            self?.publicationQueue.signInChanged()
            if self?.selectedPage == 2 { self?.dashboard.start() }
        }
        dashboard = WorkflowDashboardViewController(library: library)
        dashboard.onLocalImports = { [weak self] in self?.addSource() }
        dashboard.onSignInRequired = { [weak self] in self?.showPage(1); self?.libraryPopover.requestSignIn() }
        video.controlsStyle = .none
        video.showsFullScreenToggleButton = false
        video.videoGravity = .resizeAspect
        presentation = VideoPresentation(video: video, preview: preview)
        presentation.onExit = { [weak self] in self?.bringVideoBack() }
        sourceImport = SourceImportController()
        publicationQueue = PublicationQueue(library: library, root: sourceImport.directory)
        publicationQueue.onPublished = { [weak self] in
            if self?.drawer == "library" { self?.libraryPopover.refresh() }
        }
        publicationQueue.start()
        sourceImport.onReady = { [weak self] path in
            guard let self else { return }; self.loadTask?.cancel()
            self.loadTask = Task { do { try await self.openPackage(path) } catch { self.status.stringValue = "Could not load the local import." } }
        }
        buildStudio()
        remote = RemoteMixer(library: library)
        remote.snapshot = { [weak self] in self?.mixSnapshot() ?? [:] }
        remote.apply = { [weak self] command in self?.applyRemote(command) ?? false }
        remote.status = { [weak self] text in self?.remoteStatus.stringValue = text }
        remote.start()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshScreens),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        refreshScreens()
        refreshOutputs()
        outputTimer = Timer.scheduledTimer(timeInterval: 2, target: self,
            selector: #selector(refreshOutputs), userInfo: nil, repeats: true)
        transportTimer = Timer.scheduledTimer(timeInterval: 0.2, target: self,
            selector: #selector(refreshTransport), userInfo: nil, repeats: true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyboard(event) ? nil : event
        }
        window.center()
        if let screen = window.screen { PlayerScreens.move(window, to: screen) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        loadTask = Task {
            do {
                var path = UserDefaults.standard.string(forKey: "lastManifestPath")
                if path == nil || !FileManager.default.fileExists(atPath: path!) {
                    if let reference = Bundle.main.url(forResource: "manifest-path", withExtension: "txt") {
                        path = try String(contentsOf: reference, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                guard let path else { showPage(1); return }
                try await openPackage(URL(fileURLWithPath: path))
            } catch { status.stringValue = "Could not load saved track. Choose it again in Library." }
        }
    }

    func scrollPage(_ document: NSStackView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        NSLayoutConstraint.activate([document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)])
        return scroll
    }
    @objc func openRemote() { showRemoteGuide() }
    @objc func openInbox() { NSWorkspace.shared.open(URL(string: "http://127.0.0.1:8766/")!) }

    func button(_ title: String, _ selector: Selector, tag: Int = 0) -> NSButton {
        let button = NSButton(title: title, target: self, action: selector)
        button.tag = tag
        return button
    }

    func buildMenu() {
        let bar = NSMenu()
        let application = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Shizzle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        application.submenu = appMenu
        bar.addItem(application)
        let edit = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "Edit")
        for (title, action, key) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] {
            editMenu.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        edit.submenu = editMenu; bar.addItem(edit)
        let windows = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        let windowMenu = NSMenu(title: "Window")
        let focus = windowMenu.addItem(withTitle: "Focus video display", action: #selector(focusVideo), keyEquivalent: "2")
        focus.target = self
        let restore = windowMenu.addItem(withTitle: "Bring video back", action: #selector(bringVideoBack), keyEquivalent: "1")
        restore.target = self
        windows.submenu = windowMenu
        bar.addItem(windows)
        let playback = NSMenuItem(title: "Playback", action: nil, keyEquivalent: "")
        let playbackMenu = NSMenu(title: "Playback")
        for (title, action, key) in [("Play / Pause", #selector(togglePlay), "p"), ("Restart song", #selector(restart), "r"), ("Reset mixer", #selector(resetMix), "0"), ("Search library", #selector(searchLibrary), "f"), ("Show library", #selector(libraryShortcut), "l"), ("Show workflow", #selector(workflowShortcut), "3"), ("Show devices", #selector(devicesShortcut), "4"), ("Keyboard shortcuts", #selector(showShortcuts), "/")] {
            let item = playbackMenu.addItem(withTitle: title, action: action, keyEquivalent: key); item.target = self
        }
        playback.submenu = playbackMenu; bar.addItem(playback)
        NSApp.mainMenu = bar
        NSApp.windowsMenu = windowMenu
    }
    @objc func focusVideo() {
        if !presentation.isPresented { showVideo() }
        presentation.window?.makeKeyAndOrderFront(nil)
    }

    func buildTransport() -> NSView {
        let box = NSView()
        StudioStyle.surface(box, color: StudioStyle.sidebar, radius: 0)
        playButton.target = self; playButton.action = #selector(togglePlay)
        playButton.setAccessibilityLabel("Play / Pause")
        StudioStyle.decorate(playButton, symbol: "play.fill", prominent: true)
        playButton.widthAnchor.constraint(equalToConstant: 100).isActive = true
        let back = button("", #selector(skip), tag: -30); back.setAccessibilityLabel("Back 30 seconds")
        StudioStyle.decorate(back, symbol: "gobackward.30")
        let forward = button("", #selector(skip), tag: 30); forward.setAccessibilityLabel("Forward 30 seconds")
        StudioStyle.decorate(forward, symbol: "goforward.30")
        let restart = button("", #selector(restart)); restart.setAccessibilityLabel("Restart")
        StudioStyle.decorate(restart, symbol: "backward.end")
        masterSlider.target = self; masterSlider.action = #selector(changeMaster)
        masterSlider.setAccessibilityLabel("Master volume")
        masterSlider.widthAnchor.constraint(equalToConstant: 120).isActive = true
        masterSlider.trackFillColor = StudioStyle.accent
        deviceSummary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let top = StudioStyle.stack([restart, back, playButton, forward, deviceSummary, NSView(), StudioStyle.icon("speaker.wave.2", size: 14, color: StudioStyle.muted), masterSlider], spacing: 12)
        timeSlider.target = self; timeSlider.action = #selector(scrub); timeSlider.isContinuous = false
        timeSlider.setAccessibilityLabel("Song position"); timeSlider.trackFillColor = StudioStyle.accent
        timeSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        timeLabel.textColor = StudioStyle.muted
        let bottom = StudioStyle.stack([timeSlider, timeLabel], spacing: 16)
        let layout = StudioStyle.stack([top, bottom], vertical: true, spacing: 12)
        StudioStyle.pin(layout, to: box, inset: 20)
        StudioStyle.fillWidth(top, in: layout); StudioStyle.fillWidth(bottom, in: layout)
        return box
    }

    func buildControls() {
        devicesPage.orientation = .vertical; devicesPage.alignment = .leading; devicesPage.spacing = 20
        devicesPage.edgeInsets = NSEdgeInsets(top: 12, left: 26, bottom: 24, right: 26)
        devicesPage.addArrangedSubview(StudioStyle.label("Set the room up your way.", size: 24, weight: .semibold))
        devicesPage.addArrangedSubview(StudioStyle.label("Keep your controls close and put the performance on the big screen.", size: 13, color: StudioStyle.muted))
        outputMenu.target = self; outputMenu.action = #selector(changeOutput); outputMenu.setAccessibilityLabel("Sound output")
        outputMenu.widthAnchor.constraint(equalToConstant: 340).isActive = true
        videoScreenMenu.target = self; videoScreenMenu.action = #selector(changeVideoScreen); videoScreenMenu.setAccessibilityLabel("Video display")
        controlsScreenMenu.target = self; controlsScreenMenu.action = #selector(changeControlsScreen); controlsScreenMenu.setAccessibilityLabel("Controls display")
        for menu in [videoScreenMenu, controlsScreenMenu] { menu.widthAnchor.constraint(equalToConstant: 270).isActive = true }
        outputStatus.font = .systemFont(ofSize: 12); outputStatus.textColor = StudioStyle.muted
        remoteStatus.font = .systemFont(ofSize: 12); remoteStatus.textColor = StudioStyle.muted
        let audio = deviceCard("Sound output", subtitle: "Route Shizzle independently of the rest of your Mac.", symbol: "hifispeaker.fill", controls: [outputMenu, outputStatus])
        let displays = deviceCard("Video & controls", subtitle: "One synchronized playback session across your displays.", symbol: "display.2", controls: [StudioStyle.stack([StudioStyle.label("Video", size: 12), videoScreenMenu]), StudioStyle.stack([StudioStyle.label("Controls", size: 12), controlsScreenMenu])])
        let remoteButton = button("Open web remote", #selector(openRemote)); StudioStyle.decorate(remoteButton, symbol: "arrow.up.right")
        let relay = deviceCard("Mix from anywhere in the room", subtitle: "Use the shared web remote on your iPad or phone.", symbol: "ipad.and.iphone", controls: [remoteStatus, remoteButton])
        let inbox = button("Open source inbox", #selector(openInbox)); StudioStyle.decorate(inbox, symbol: "tray.and.arrow.down")
        for card in [audio, displays, relay] { devicesPage.addArrangedSubview(card); StudioStyle.fillWidth(card, in: devicesPage) }
        devicesPage.addArrangedSubview(inbox)
        devicesPage.addArrangedSubview(StudioStyle.label("Local source acquisition is available while the Mac download service is running.", size: 11, color: StudioStyle.muted))
    }
    func deviceCard(_ title: String, subtitle: String, symbol: String, controls: [NSView]) -> NSView {
        let box = NSView(); StudioStyle.surface(box)
        let titleRow = StudioStyle.stack([StudioStyle.icon(symbol, size: 20), StudioStyle.label(title, size: 17, weight: .semibold)])
        let stack = StudioStyle.stack([titleRow, StudioStyle.label(subtitle, size: 12, color: StudioStyle.muted)] + controls, vertical: true, spacing: 12)
        StudioStyle.pin(stack, to: box, inset: 20)
        return box
    }
    func buildStemControls(_ session: NativeSession) {
        for view in stemRows.arrangedSubviews { stemRows.removeArrangedSubview(view); view.removeFromSuperview() }
        let colors: [NSColor] = [StudioStyle.accent, .systemOrange, .systemBlue, .systemPink, .systemPurple, .systemYellow]
        for (index, stem) in session.package.manifest.stems.enumerated() {
            let label = StudioStyle.label("\(index + 1)  \(stem.name)", size: 12, weight: .semibold)
            let slider = StudioStemSlider(value: 1, minValue: 0, maxValue: 1, target: self, action: #selector(changeGain))
            slider.onFocus = { [weak self] in self?.highlightStem(index) }
            slider.tag = index; slider.isVertical = false; slider.trackFillColor = colors[index]
            slider.setAccessibilityLabel("\(stem.name) level")
            slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 95).isActive = true
            let mute = button("M", #selector(muteStem), tag: index); mute.setButtonType(.toggle); mute.setAccessibilityLabel("Mute \(stem.name)")
            let solo = button("S", #selector(soloStem), tag: index); solo.setButtonType(.toggle); solo.setAccessibilityLabel("Solo \(stem.name)")
            for button in [mute, solo] { button.bezelStyle = .rounded; button.controlSize = .small; button.widthAnchor.constraint(equalToConstant: 30).isActive = true }
            let buttons = StudioStyle.stack([mute, solo], spacing: 5)
            label.widthAnchor.constraint(equalToConstant: 78).isActive = true
            let row = StudioStyle.stack([label, slider, buttons], spacing: 9)
            row.alignment = .centerY
            row.edgeInsets = NSEdgeInsets(top: 16, left: 8, bottom: 14, right: 8)
            row.identifier = NSUserInterfaceItemIdentifier("stem-\(index)")
            StudioStyle.surface(row)
            stemRows.addArrangedSubview(row)
            StudioStyle.fillWidth(row, in: stemRows)
        }
        syncMixControls()
        connectStemKeyViews()
    }

    @objc func showLibrary(_ sender: NSButton) { showPage(1) }

    func load(_ track: LibraryTrack) {
        loadTask?.cancel()
        loadRevision += 1
        loadingPackage = true
        showPage(0)
        session?.pause()
        status.stringValue = "Loading \(track.title)…"
        let revision = loadRevision
        loadTask = Task {
            defer { if revision == loadRevision { loadingPackage = false; refreshTransport() } }
            do {
                let path = try await library.package(trackID: track.id) { [weak self] message in
                    if !Task.isCancelled { self?.status.stringValue = "\(track.title) · \(message)" }
                }
                try Task.checkCancellation()
                try await openPackage(path, title: track.title, artist: track.artist)
            } catch is CancellationError { }
            catch LibraryError.signInRequired { status.stringValue = "Open Library to sign in again." }
            catch { status.stringValue = "Could not load \(track.title): \(error)" }
        }
    }

    func openPackage(_ path: URL, title: String? = nil, artist: String? = nil) async throws {
        let package = try await Task.detached { try Package(path) }.value
        try Task.checkCancellation()
        let next = try await NativeSession(package: package)
        try Task.checkCancellation()
        if let previous = session {
            previous.pause()
            for (index, stem) in next.package.manifest.stems.enumerated() {
                if let old = previous.package.manifest.stems.firstIndex(where: { $0.id == stem.id }) {
                    next.faders[index] = previous.faders[old]
                    next.muted[index] = previous.muted[old]
                    next.solos[index] = previous.solos[old]
                }
            }
            next.updateMix()
        }
        next.player.volume = masterSlider.floatValue
        next.player.audioOutputDeviceUniqueID = outputUID
        heldMute = nil
        session = next
        welcome.isHidden = true
        currentTitle = title ?? next.package.manifest.title
        video.player = next.player
        let artist = artist ?? next.package.manifest.artist
        status.stringValue = ""
        songTitle.stringValue = currentTitle ?? "Untitled"
        artistLabel.stringValue = artist.isEmpty ? "Six stems · native playback" : artist
        cacheLabel.stringValue = path.path.contains("/proofs/") ? "Local package" : "On this Mac · ready to play"
        timeSlider.maxValue = next.package.manifest.duration
        buildStemControls(next)
        refreshOutputs()
        refreshTransport()
        UserDefaults.standard.set(path.path, forKey: "lastManifestPath")
        remote.publish()
    }

    @objc func refreshTransport() {
        playButton.isEnabled = session != nil && outputReady && !loadingPackage
        timeSlider.isEnabled = session != nil && !loadingPackage
        guard let session else { return }
        if session.item.status == .failed {
            playButton.isEnabled = false
            playbackBadge.stringValue = "PLAYBACK ERROR"
            status.stringValue = "This track could not play. Open Library to load it again."
            return
        }
        let playing = session.player.rate != 0
        if !playing { setChromeVisible(true) }
        playButton.title = playing ? "Pause" : "Play"
        playButton.attributedTitle = NSAttributedString(string: playButton.title, attributes: [.foregroundColor: StudioStyle.background, .font: NSFont.systemFont(ofSize: 12, weight: .bold)])
        playButton.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: nil)
        playbackBadge.stringValue = loadingPackage ? "LOADING" : (playing ? "NOW PLAYING" : "READY TO PLAY")
        let seconds = session.player.currentTime().seconds
        if seconds.isFinite {
            // Leave a mouse drag alone until the user releases the scrubber.
            if NSEvent.pressedMouseButtons == 0 { timeSlider.doubleValue = seconds }
            func format(_ value: Double) -> String {
                let n = max(0, Int(value))
                return "\(n / 60):\(String(format: "%02d", n % 60))"
            }
            timeLabel.stringValue = "\(format(seconds)) / \(format(session.package.manifest.duration))"
        }
    }
    @objc func scrub(_ sender: NSSlider) {
        guard !loadingPackage, let session else { return }
        let target = sender.doubleValue
        Task { _ = await session.seek(target) }
    }
    @objc func changeMaster(_ sender: NSSlider) {
        session?.player.volume = sender.floatValue
        remote.publish()
    }

    @objc func refreshScreens() {
        let screens = NSScreen.screens
        let previousVideo = videoScreenMenu.selectedItem?.representedObject as? String
            ?? UserDefaults.standard.string(forKey: "videoDisplay")
        let controls = window.screen ?? NSScreen.main
        for menu in [videoScreenMenu, controlsScreenMenu] {
            menu.removeAllItems()
            for screen in screens {
                menu.addItem(withTitle: screen.localizedName)
                menu.lastItem?.representedObject = PlayerScreens.id(screen)
            }
        }
        let preferred = PlayerScreens.find(previousVideo)
            ?? screens.first(where: { $0 != controls }) ?? screens.first
        if let preferred { selectScreen(preferred, in: videoScreenMenu) }
        if let controls { selectScreen(controls, in: controlsScreenMenu) }
        if presentation.isPresented {
            if let screen = PlayerScreens.find(presentation.screenID) { presentation.show(on: screen) }
            else { bringVideoBack() }
        }
    }
    func selectScreen(_ screen: NSScreen, in menu: NSPopUpButton) {
        if let item = menu.itemArray.first(where: { $0.representedObject as? String == PlayerScreens.id(screen) }) {
            menu.select(item)
        }
    }
    @objc func changeControlsScreen() {
        guard let screen = PlayerScreens.find(controlsScreenMenu.selectedItem?.representedObject as? String) else { return }
        if presentation.screenID == PlayerScreens.id(screen) { bringVideoBack() }
        PlayerScreens.move(window, to: screen)
        window.makeKeyAndOrderFront(nil)
    }
    @objc func changeVideoScreen() {
        let id = videoScreenMenu.selectedItem?.representedObject as? String
        UserDefaults.standard.set(id, forKey: "videoDisplay")
        if presentation.isPresented { showVideo() }
    }
    @objc func toggleVideoWindow() {
        presentation.isPresented ? bringVideoBack() : showVideo()
    }
    func showVideo() {
        guard let screen = PlayerScreens.find(videoScreenMenu.selectedItem?.representedObject as? String) else { return }
        UserDefaults.standard.set(PlayerScreens.id(screen), forKey: "videoDisplay")
        presentation.show(on: screen)
        videoButton.title = "Bring video back"
        if window.screen == screen, let other = NSScreen.screens.first(where: { $0 != screen }) {
            PlayerScreens.move(window, to: other)
            selectScreen(other, in: controlsScreenMenu)
        }
        window.makeKeyAndOrderFront(nil)
    }
    @objc func bringVideoBack() {
        showPage(0)
        presentation.restore()
        videoButton.title = "Present video"
        if let screen = window.screen { PlayerScreens.move(window, to: screen) }
        video.controlsStyle = .none
        window.makeKeyAndOrderFront(nil)
    }

    func mixSnapshot() -> [String: Any] {
        let ids = ["vocals", "drums", "bass", "guitar", "piano", "shizzle"]
        var gains: [String: Double] = [:], mutes: [String: Bool] = [:], solos: [String: Bool] = [:]
        for id in ids {
            let index = session?.package.manifest.stems.firstIndex(where: { $0.id == id })
            let value = index.map { session!.faders[$0] } ?? 1
            gains[id] = value <= 0 ? -60 : max(-60, 20 * log10(Double(value)))
            mutes[id] = index.map { session!.muted[$0] } ?? false
            solos[id] = index.map { session!.solos[$0] } ?? false
        }
        return ["type": "state", "track": currentTitle as Any? ?? NSNull(),
            "gains": gains, "mutes": mutes, "solos": solos, "master": masterSlider.doubleValue]
    }

    func applyRemote(_ command: [String: Any]) -> Bool {
        guard let session, let type = command["type"] as? String else { return false }
        func number(_ key: String, min: Double, max: Double) -> Double? {
            guard let n = command[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  n.doubleValue.isFinite, n.doubleValue >= min, n.doubleValue <= max else { return nil }
            return n.doubleValue
        }
        if type == "master", let value = number("value", min: 0, max: 1) {
            masterSlider.doubleValue = value
            session.player.volume = Float(value)
            return true
        }
        guard let id = command["stem"] as? String,
              let index = session.package.manifest.stems.firstIndex(where: { $0.id == id }) else { return false }
        if type == "mix", let db = number("gainDb", min: -60, max: 12) {
            // This AVAudioMix prototype exposes attenuation, as its local faders
            // do. Publish the actual clamped value back to every remote surface.
            session.faders[index] = Float(pow(10, min(0, db) / 20))
        } else if ["mute", "solo"].contains(type), let value = command["on"] as? NSNumber,
                  CFGetTypeID(value) == CFBooleanGetTypeID() {
            if type == "mute" { session.muted[index] = value.boolValue }
            else { session.solos[index] = value.boolValue }
        } else { return false }
        session.updateMix()
        syncMixControls()
        return true
    }

    func syncMixControls() {
        guard let session else { return }
        func update(_ container: NSView) {
            for view in container.subviews {
                if let slider = view as? NSSlider { slider.floatValue = session.faders[slider.tag] }
                if let button = view as? NSButton {
                    if button.action == #selector(muteStem) { button.state = session.muted[button.tag] ? .on : .off }
                    if button.action == #selector(soloStem) { button.state = session.solos[button.tag] ? .on : .off }
                }
                update(view)
            }
        }
        update(stemRows)
    }

    @objc func togglePlay() {
        guard !loadingPackage, let session else { return }
        refreshOutputs()
        guard outputReady else { return }
        session.togglePlayPause()
        revealControls()
    }
    @objc func refreshOutputs() {
        do {
            let outputs = try AudioOutputs.connected()
            let defaultUID = try AudioOutputs.defaultUID()
            let defaultName = outputs.first(where: { $0.uid == defaultUID })?.name ?? "Unavailable"
            let titles = ["System default (\(defaultName))"] + outputs.map(\.name)
            let uids = [""] + outputs.map(\.uid)
            let selected = outputUID.flatMap { uids.firstIndex(of: $0) } ?? 0
            let missing = outputUID != nil && !outputs.contains(where: { $0.uid == outputUID })
            let menuTitles = titles + (missing ? ["\(outputName) — disconnected"] : [])
            let menuUIDs = uids + (missing ? [outputUID!] : [])
            if outputMenu.itemTitles != menuTitles || outputMenu.itemArray.map({ $0.representedObject as? String }) != menuUIDs.map({ Optional($0) }) {
                outputMenu.removeAllItems()
                for (title, uid) in zip(menuTitles, menuUIDs) {
                    outputMenu.addItem(withTitle: title)
                    outputMenu.lastItem?.representedObject = uid
                }
            }
            outputMenu.selectItem(at: missing ? menuTitles.count - 1 : selected)
            if let session, session.player.audioOutputDeviceUniqueID != outputUID {
                session.player.audioOutputDeviceUniqueID = outputUID
            }
            outputReady = !missing && (outputUID != nil || outputs.contains(where: { $0.uid == defaultUID }))
            if outputReady {
                if let heldMute, let session { session.player.isMuted = heldMute; self.heldMute = nil }
                video.controlsStyle = .none
                let name = outputs.first(where: { $0.uid == outputUID })?.name ?? defaultName
                deviceSummary.stringValue = name
                outputStatus.stringValue = "Output: \(name) · Output choice applies to Shizzle only"
            } else {
                if let session { holdForOutput(session) }
                deviceSummary.stringValue = "Output disconnected"
                outputStatus.stringValue = "\(missing ? outputName : "System output") is unavailable. Connect it or choose another output."
            }
        } catch {
            outputReady = false
            if let session { holdForOutput(session) }
            outputStatus.stringValue = "\(error)"
        }
    }
    func holdForOutput(_ session: NativeSession) {
        session.pause()
        if heldMute == nil { heldMute = session.player.isMuted }
        session.player.isMuted = true
        video.controlsStyle = .none
    }
    @objc func changeOutput() {
        guard let item = outputMenu.selectedItem, let uid = item.representedObject as? String else { return }
        outputUID = uid.isEmpty ? nil : uid
        outputName = item.title
        refreshOutputs()
        if outputReady {
            UserDefaults.standard.set(outputUID, forKey: "audioOutputUID")
            UserDefaults.standard.set(outputName, forKey: "audioOutputName")
        }
    }
    @objc func skip(_ sender: NSButton) {
        guard !loadingPackage, let session else { return }
        Task { _ = await session.seek(session.player.currentTime().seconds + Double(sender.tag)) }
    }
    @objc func restart() { guard !loadingPackage, let session else { return }; Task { _ = await session.seek(0) } }
    @objc func changeGain(_ sender: NSSlider) {
        session?.faders[sender.tag] = sender.floatValue
        session?.updateMix()
        remote.publish()
    }
    @objc func muteStem(_ sender: NSButton) {
        session?.muted[sender.tag] = sender.state == .on
        session?.updateMix()
        remote.publish()
    }
    @objc func soloStem(_ sender: NSButton) {
        guard let session else { return }
        session.solos[sender.tag] = sender.state == .on
        session.updateMix()
        remote.publish()
    }
    @objc func resetMix() {
        guard let session else { return }
        session.faders = Array(repeating: 1, count: 6)
        session.muted = Array(repeating: false, count: 6)
        session.solos = Array(repeating: false, count: 6)
        syncMixControls()
        session.updateMix()
        remote.publish()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === window { NSApp.terminate(nil) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        loadTask?.cancel()
        hideControlsTask?.cancel(); closeDrawerTask?.cancel()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        dashboard?.stop()
        remote.stop()
        outputTimer?.invalidate()
        transportTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
        presentation.restore()
    }
}
