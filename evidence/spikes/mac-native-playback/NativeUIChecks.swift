import AppKit
import AVFoundation

/// Exercise the real responder chain without bringing a test window in front of
/// the user's application. Events are passed to the handler, never posted to OS.
@MainActor
private final class NativeUICheckWindow: NSWindow {
    override func makeKeyAndOrderFront(_ sender: Any?) { }
}

@MainActor
func nativeUIChecks(_ manifest: URL) async throws {
    _ = NSApplication.shared
    let app = AppDelegate()
    app.remote = RemoteMixer(library: app.library) // Intentionally never started.
    let session = try await NativeSession(package: Package(manifest))
    session.player.isMuted = true
    app.session = session
    let window = NativeUICheckWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1000, height: 500),
        styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    app.window = window
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 500))
    window.contentView = content
    app.stemRows.frame = NSRect(x: 10, y: 100, width: 950, height: 280)
    content.addSubview(app.stemRows)
    content.addSubview(app.masterSlider)
    content.addSubview(app.playButton)
    app.buildStemControls(session)
    let text = NSTextView(frame: NSRect(x: 10, y: 10, width: 300, height: 40))
    content.addSubview(text)
    defer {
        session.pause()
        app.remote.stop()
        window.close()
    }

    var results: [[String: Any]] = []
    func check(_ passed: Bool, _ name: String) {
        results.append(["check": name, "passed": passed])
    }
    func event(_ code: UInt16, _ characters: String, flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: repeatKey, keyCode: code)
    }
    func handle(_ code: UInt16, _ characters: String, flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) -> Bool {
        guard let key = event(code, characters, flags: flags, repeatKey: repeatKey) else { return false }
        return app.handleKeyboard(key)
    }
    func gain(_ index: Int) -> Float {
        guard let parameters = session.item.audioMix?.inputParameters[index] else { return -1 }
        var start: Float = -1, end: Float = -1
        guard parameters.getVolumeRamp(for: .zero, startVolume: &start, endVolume: &end, timeRange: nil) else { return -1 }
        return start
    }
    func expectedGain(_ index: Int) -> Float {
        Float(pow(10, (session.package.manifest.stems[index].default_gain_db ?? 0) / 20))
            * NativeSession.fixedMasterHeadroomLinear * session.faders[index]
    }
    func focus(_ index: Int) -> Bool {
        guard let slider = app.stemSliders().first(where: { $0.tag == index }) else { return false }
        return window.makeFirstResponder(slider)
    }

    check(!window.isVisible, "test window remains hidden")
    check(event(49, " ")?.window === window, "constructed event resolves test window")
    check(window.makeFirstResponder(text), "text editor can receive test focus")
    for (code, characters) in [(UInt16(18), "1"), (46, "m"), (1, "s"), (49, " ")] {
        let oldFaders = session.faders, oldMuted = session.muted, oldSolos = session.solos
        check(!handle(code, characters) && session.faders == oldFaders && session.muted == oldMuted
            && session.solos == oldSolos && window.firstResponder === text,
            "text editor preserves \(characters == " " ? "Space" : characters) input")
    }

    check(focus(0), "stem slider can receive test focus")
    let numberCodes: [UInt16] = [18, 19, 20, 21, 23, 22]
    for index in 0..<6 {
        let consumed = handle(numberCodes[index], String(index + 1))
        check(consumed && window.firstResponder === app.stemSliders().first(where: { $0.tag == index }),
            "number \(index + 1) focuses its stem")
    }
    check(handle(124, "\u{F703}") && window.firstResponder === app.stemSliders().first,
        "Right wraps last stem to first")
    check(handle(123, "\u{F702}") && window.firstResponder === app.stemSliders().last,
        "Left wraps first stem to last")
    _ = focus(0)
    session.faders[0] = 0.5; session.updateMix(); app.syncMixControls()
    check(handle(126, "\u{F700}") && abs(session.faders[0] - 0.55) < 0.00001
        && abs(gain(0) - expectedGain(0)) < 0.00001, "Up raises actual mix gain by five percent")
    check(handle(125, "\u{F701}", flags: .shift) && abs(session.faders[0] - 0.54) < 0.00001
        && abs(gain(0) - expectedGain(0)) < 0.00001, "Shift Down lowers actual mix gain by one percent")
    session.faders[0] = 1; session.updateMix()
    check(handle(126, "\u{F700}") && session.faders[0] == 1, "Up clamps at unity")
    session.faders[0] = 0; session.updateMix()
    check(handle(125, "\u{F701}") && session.faders[0] == 0, "Down clamps at zero")
    session.faders[0] = 0.5; session.updateMix()
    check(handle(49, " ") && session.muted[0] && gain(0) == 0, "Space mutes the focused stem in actual mix")
    check(handle(46, "m") && !session.muted[0] && abs(gain(0) - expectedGain(0)) < 0.00001,
        "M restores the focused stem in actual mix")
    check(handle(1, "s") && session.solos[0] && gain(1) == 0 && gain(0) > 0,
        "S solos focused stem and silences other mix inputs")
    check(!handle(1, "s", repeatKey: true) && session.solos[0], "repeated S does not toggle solo again")
    check(handle(1, "s") && !session.solos[0] && gain(1) > 0, "S restores other stems when solo clears")
    let beforeCommand = session.muted
    check(!handle(46, "m", flags: .command) && session.muted == beforeCommand,
        "Command-modified key bypasses local mixer shortcut")
    check(app.stemSliders().enumerated().allSatisfy { index, slider in
        slider.nextKeyView === (index == 5 ? app.masterSlider : app.stemSliders()[index + 1])
    }, "Tab key-view links run through all stems then master")

    app.loadingPackage = true
    session.pause()
    let target = min(2.0, session.package.manifest.duration / 4)
    let seekReady = await session.seek(target)
    check(seekReady, "loading-guard check positions paused session")
    app.togglePlay()
    try await Task.sleep(for: .milliseconds(300))
    check(session.player.rate == 0 && abs(session.player.currentTime().seconds - target) < 0.05,
        "play handler cannot resume old session while loading")
    session.pause()
    _ = await session.seek(target)
    app.restart()
    try await Task.sleep(for: .milliseconds(200))
    check(abs(session.player.currentTime().seconds - target) < 0.05,
        "restart handler cannot seek old session while loading")
    _ = await session.seek(target)
    let skip = NSButton(); skip.tag = 30
    app.skip(skip)
    try await Task.sleep(for: .milliseconds(200))
    check(abs(session.player.currentTime().seconds - target) < 0.05,
        "skip handler cannot seek old session while loading")
    app.loadingPackage = false

    let catalog = LibraryPopover(library: app.library)
    _ = catalog.view
    catalog.tracks = [LibraryTrack(id: "test-catalog-row", title: session.package.manifest.title,
        artist: session.package.manifest.artist, duration: session.package.manifest.duration)]
    let notice = "Refresh failed · showing last catalog snapshot"
    catalog.catalogNotice = notice
    catalog.search.stringValue = ""
    catalog.filter()
    check(catalog.message.stringValue.contains(notice) && catalog.visible.count == 1,
        "filter preserves stale notice with retained catalog")
    catalog.search.stringValue = "__no_matching_song__"
    catalog.filter()
    check(catalog.message.stringValue.contains(notice) && catalog.visible.isEmpty,
        "search preserves stale notice with zero results")
    catalog.search.stringValue = ""
    catalog.sort.selectItem(at: 2)
    catalog.filter()
    check(catalog.message.stringValue.contains(notice) && catalog.visible.count == 1,
        "sorting preserves stale notice")
    var selectedID: String?
    catalog.onSelect = { selectedID = $0.id }
    catalog.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    if let enter = event(36, "\r") { catalog.table.keyDown(with: enter) }
    check(selectedID == "test-catalog-row", "Return loads the selected catalog row through its callback")
    check(!window.isVisible, "keyboard checks never show a window")

    let stageApp = AppDelegate()
    let stageWindow = NativeUICheckWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1220, height: 850), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    stageWindow.isReleasedWhenClosed = false; stageApp.window = stageWindow
    stageApp.session = session; stageApp.remote = RemoteMixer(library: stageApp.library)
    stageApp.libraryPopover = LibraryPopover(library: stageApp.library)
    stageApp.dashboard = WorkflowDashboardViewController(library: stageApp.library)
    stageApp.sourceImport = SourceImportController()
    stageApp.presentation = VideoPresentation(video: stageApp.video, preview: stageApp.preview)
    stageApp.buildStudio(); stageApp.buildStemControls(session)
    for size in [NSSize(width: 1220, height: 850), NSSize(width: 960, height: 700)] {
        stageWindow.setContentSize(size); stageWindow.contentView?.layoutSubtreeIfNeeded()
        check(stageApp.preview.frame == stageApp.stage.bounds, "video fills stage at \(Int(size.width)) by \(Int(size.height))")
        stageApp.openDrawer("mixer", pinned: false)
        stageWindow.contentView?.layoutSubtreeIfNeeded()
        check(stageApp.stemSliders().allSatisfy { $0.bounds.width >= 95 && !$0.isHiddenOrHasHiddenAncestor }, "all six faders remain available at \(Int(size.width))")
        stageApp.closeDrawer()
    }
    stageApp.stagePointer(NSPoint(x: stageApp.stage.bounds.width - 2, y: 300))
    check(stageApp.drawer == "mixer" && !stageApp.drawerPinned, "right edge reveals unpinned mixer")
    stageApp.focusStem(0)
    check(stageApp.drawerPinned && stageWindow.firstResponder === stageApp.stemSliders().first, "keyboard reveals and pins mixer before focusing fader")
    stageApp.closeDrawer()
    check(stageApp.drawerHost.isHidden && !((stageWindow.firstResponder as? NSView).map({ $0.isDescendant(of: stageApp.drawerHost) }) ?? false), "closing drawer removes hidden keyboard focus")
    stageApp.setChromeVisible(false)
    check(stageApp.stageHeader.isHidden && stageApp.stageTransport.isHidden && !stageApp.preview.isHidden, "hiding chrome leaves the video visible")
    stageApp.revealControls()
    check(!stageApp.stageHeader.isHidden && !stageApp.stageTransport.isHidden, "interaction reveals transport and navigation")
    stageApp.hideControlsTask?.cancel(); stageApp.closeDrawerTask?.cancel(); stageWindow.close()
    let importer = SourceImportController()
    importer.select(manifest.deletingLastPathComponent().appendingPathComponent("video.mp4"))
    check(importer.file != nil && !importer.title.stringValue.isEmpty, "video selection sets file and editable title")
    importer.source.stringValue = "https://youtu.be/nohQReM7BpI"
    importer.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: importer.source))
    check(importer.file == nil, "pasting a link supersedes the previous file selection")
    check(SourceImportController.canonicalYouTube("https://youtu.be/nohQReM7BpI?tracking=discard") == "https://www.youtube.com/watch?v=nohQReM7BpI", "YouTube import strips tracking parameters")
    check(SourceImportController.canonicalYouTube("https://youtube.com.evil.example/watch?v=nohQReM7BpI") == nil, "YouTube import rejects unrelated hosts")
    check(SourceImportController.canonicalYouTube("https://youtube.com/playlist?list=example") == nil, "YouTube import rejects playlist-only URLs")

    let failed = results.filter { $0["passed"] as? Bool == false }
    let report: [String: Any] = ["suite": "native-ui-handlers", "checks": results,
        "passed": results.count - failed.count, "failed": failed.count,
        "limits": "Direct handler/responder tests in a hidden window; does not validate OS-delivered events, visual focus, or physical audio."]
    let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: data, as: UTF8.self))
    if !failed.isEmpty { throw ProbeError.invalid("Native UI checks: \(failed.count) of \(results.count) failed; see complete ledger above") }
}
