import AppKit
import AVFoundation
import AVKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var session: NativeSession?
    let status = NSTextField(labelWithString: "Loading local package…")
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 950),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Shizzle — Mac Player & Mixer"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 900, height: 660)
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 7
        root.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(root)
        NSLayoutConstraint.activate([root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(lessThanOrEqualTo: window.contentView!.bottomAnchor)])
        root.addArrangedSubview(status)
        root.addArrangedSubview(NSStackView(views: [button("Library", #selector(showLibrary)),
            NSTextField(labelWithString: "Shared with shizzle.systems")]))
        video.controlsStyle = .inline
        video.showsFullScreenToggleButton = false
        video.videoGravity = .resizeAspect
        root.addArrangedSubview(preview)
        preview.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 240).isActive = true
        presentation = VideoPresentation(video: video, preview: preview)
        presentation.onExit = { [weak self] in self?.bringVideoBack() }
        buildControls()
        libraryPopover = LibraryPopover(library: library)
        libraryPopover.onSelect = { [weak self] track in self?.load(track) }
        libraryPopover.onSignIn = { [weak self] in self?.remote.start() }
        remote = RemoteMixer(library: library)
        remote.snapshot = { [weak self] in self?.mixSnapshot() ?? [:] }
        remote.apply = { [weak self] command in self?.applyRemote(command) ?? false }
        remote.status = { [weak self] text in self?.remoteStatus.stringValue = text }
        remote.start()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshScreens),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        refreshScreens()
        transportTimer = Timer.scheduledTimer(timeInterval: 0.2, target: self,
            selector: #selector(refreshTransport), userInfo: nil, repeats: true)
        window.center()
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
                guard let path else { status.stringValue = "Choose a song from Library"; return }
                try await openPackage(URL(fileURLWithPath: path))
            } catch { status.stringValue = "Could not load: \(error)" }
        }
    }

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
        let windows = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        let windowMenu = NSMenu(title: "Window")
        let focus = windowMenu.addItem(withTitle: "Focus video display", action: #selector(focusVideo), keyEquivalent: "2")
        focus.target = self
        let restore = windowMenu.addItem(withTitle: "Bring video back", action: #selector(bringVideoBack), keyEquivalent: "1")
        restore.target = self
        windows.submenu = windowMenu
        bar.addItem(windows)
        NSApp.mainMenu = bar
        NSApp.windowsMenu = windowMenu
    }
    @objc func focusVideo() {
        if !presentation.isPresented { showVideo() }
        presentation.window?.makeKeyAndOrderFront(nil)
    }

    func buildControls() {
        let transport = NSStackView(views: [button("Play / Pause", #selector(togglePlay)),
            button("−30 seconds", #selector(skip), tag: -30), button("+30 seconds", #selector(skip), tag: 30),
            button("Restart", #selector(restart)), button("Reset mix", #selector(resetMix))])
        root.addArrangedSubview(transport)
        timeSlider.target = self
        timeSlider.action = #selector(scrub)
        timeSlider.isContinuous = false
        timeSlider.setAccessibilityLabel("Song position")
        timeSlider.widthAnchor.constraint(equalToConstant: 620).isActive = true
        root.addArrangedSubview(NSStackView(views: [timeSlider, timeLabel]))
        outputMenu.target = self
        outputMenu.action = #selector(changeOutput)
        outputMenu.setAccessibilityLabel("Sound output")
        outputMenu.widthAnchor.constraint(equalToConstant: 360).isActive = true
        root.addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: "Sound output"), outputMenu]))
        root.addArrangedSubview(outputStatus)
        refreshOutputs()
        outputTimer = Timer.scheduledTimer(timeInterval: 2, target: self,
            selector: #selector(refreshOutputs), userInfo: nil, repeats: true)
        videoScreenMenu.setAccessibilityLabel("Video display")
        videoScreenMenu.target = self
        videoScreenMenu.action = #selector(changeVideoScreen)
        videoScreenMenu.widthAnchor.constraint(equalToConstant: 260).isActive = true
        videoButton.target = self
        videoButton.action = #selector(toggleVideoWindow)
        root.addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: "Video display"), videoScreenMenu, videoButton]))
        controlsScreenMenu.setAccessibilityLabel("Controls display")
        controlsScreenMenu.target = self
        controlsScreenMenu.action = #selector(changeControlsScreen)
        controlsScreenMenu.widthAnchor.constraint(equalToConstant: 260).isActive = true
        root.addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: "Controls display"), controlsScreenMenu]))
        root.addArrangedSubview(remoteStatus)
        stemRows.orientation = .vertical
        stemRows.alignment = .leading
        stemRows.spacing = 7
        root.addArrangedSubview(stemRows)
        masterSlider.target = self
        masterSlider.action = #selector(changeMaster)
        masterSlider.widthAnchor.constraint(equalToConstant: 420).isActive = true
        masterSlider.setAccessibilityLabel("Master volume")
        root.addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: "Master volume"), masterSlider]))
    }

    func buildStemControls(_ session: NativeSession) {
        for view in stemRows.arrangedSubviews { stemRows.removeArrangedSubview(view); view.removeFromSuperview() }
        for (index, stem) in session.package.manifest.stems.enumerated() {
            let label = NSTextField(labelWithString: stem.name)
            label.widthAnchor.constraint(equalToConstant: 90).isActive = true
            let slider = NSSlider(value: 1, minValue: 0, maxValue: 1, target: self, action: #selector(changeGain))
            slider.tag = index
            slider.setAccessibilityLabel("\(stem.name) level")
            slider.widthAnchor.constraint(equalToConstant: 420).isActive = true
            let mute = button("Mute \(stem.name)", #selector(muteStem), tag: index)
            mute.setButtonType(.toggle)
            let solo = button("Solo \(stem.name)", #selector(soloStem), tag: index)
            solo.setButtonType(.toggle)
            stemRows.addArrangedSubview(NSStackView(views: [label, slider, mute, solo]))
        }
        syncMixControls()
    }

    @objc func showLibrary(_ sender: NSButton) { libraryPopover.show(from: sender) }

    func load(_ track: LibraryTrack) {
        loadTask?.cancel()
        session?.player.pause()
        status.stringValue = "Loading \(track.title)…"
        loadTask = Task {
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
            previous.player.pause()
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
        currentTitle = title ?? next.package.manifest.title
        video.player = next.player
        let artist = artist ?? next.package.manifest.artist
        status.stringValue = [artist, currentTitle ?? ""].filter { !$0.isEmpty }.joined(separator: " — ") + " · Native playback"
        timeSlider.maxValue = next.package.manifest.duration
        buildStemControls(next)
        refreshOutputs()
        refreshTransport()
        UserDefaults.standard.set(path.path, forKey: "lastManifestPath")
        remote.publish()
    }

    @objc func refreshTransport() {
        guard let session else { return }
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
        guard let session else { return }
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
        window.setContentSize(NSSize(width: window.frame.width, height: 650))
        if window.screen == screen, let other = NSScreen.screens.first(where: { $0 != screen }) {
            PlayerScreens.move(window, to: other)
            selectScreen(other, in: controlsScreenMenu)
        }
        window.makeKeyAndOrderFront(nil)
    }
    @objc func bringVideoBack() {
        presentation.restore()
        videoButton.title = "Show video full screen"
        window.setContentSize(NSSize(width: window.frame.width, height: 950))
        if let screen = window.screen { PlayerScreens.move(window, to: screen) }
        video.controlsStyle = outputReady ? .inline : .none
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
        for row in stemRows.arrangedSubviews.compactMap({ $0 as? NSStackView }) {
            for view in row.arrangedSubviews {
                if let slider = view as? NSSlider { slider.floatValue = session.faders[slider.tag] }
                if let button = view as? NSButton {
                    if button.action == #selector(muteStem) { button.state = session.muted[button.tag] ? .on : .off }
                    if button.action == #selector(soloStem) { button.state = session.solos[button.tag] ? .on : .off }
                }
            }
        }
    }

    @objc func togglePlay() {
        guard let session else { return }
        refreshOutputs()
        guard outputReady else { return }
        session.player.rate == 0 ? session.player.play() : session.player.pause()
    }
    @objc func refreshOutputs() {
        guard let session else { return }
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
            if session.player.audioOutputDeviceUniqueID != outputUID {
                session.player.audioOutputDeviceUniqueID = outputUID
            }
            outputReady = !missing && (outputUID != nil || outputs.contains(where: { $0.uid == defaultUID }))
            if outputReady {
                if let heldMute { session.player.isMuted = heldMute; self.heldMute = nil }
                video.controlsStyle = presentation.isPresented ? .none : .inline
                let name = outputs.first(where: { $0.uid == outputUID })?.name ?? defaultName
                outputStatus.stringValue = "Output: \(name) · Output choice applies to Shizzle only"
            } else {
                holdForOutput(session)
                outputStatus.stringValue = "\(missing ? outputName : "System output") is unavailable. Connect it or choose another output."
            }
        } catch {
            outputReady = false
            holdForOutput(session)
            outputStatus.stringValue = "\(error)"
        }
    }
    func holdForOutput(_ session: NativeSession) {
        session.player.pause()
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
        guard let session else { return }
        Task { _ = await session.seek(session.player.currentTime().seconds + Double(sender.tag)) }
    }
    @objc func restart() { guard let session else { return }; Task { _ = await session.seek(0) } }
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
        remote.stop()
        outputTimer?.invalidate()
        transportTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
        presentation.restore()
    }
}
