import AppKit
import CoreImage
import QuartzCore

@MainActor
final class StageStackView: NSStackView {
    override var isFlipped: Bool { true }
}

@MainActor
final class StageView: NSView {
    var moved: (NSPoint) -> Void = { _ in }
    var exited: () -> Void = {}
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseMoved(with event: NSEvent) { moved(convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { exited() }
}

@MainActor
extension AppDelegate {
    func buildStudio() {
        StudioStyle.pin(stage, to: window.contentView!)
        StudioStyle.pin(preview, to: stage)
        stage.wantsLayer = true; stage.layer?.backgroundColor = NSColor.black.cgColor
        stage.moved = { [weak self] point in self?.stagePointer(point) }
        stage.exited = { [weak self] in self?.scheduleDrawerClose() }

        welcome.orientation = .vertical; welcome.alignment = .centerX; welcome.spacing = 18
        let brand = StudioStyle.label("shizzle", size: 58, weight: .heavy)
        let intro = StudioStyle.label("Your music. Your mix.", size: 19, color: StudioStyle.muted)
        let add = button("Add video or YouTube link", #selector(addSource)); StudioStyle.decorate(add, symbol: "plus", prominent: true)
        let browse = button("Browse library", #selector(libraryShortcut)); StudioStyle.decorate(browse, symbol: "music.note.list")
        for view in [brand, intro, add, browse] { welcome.addArrangedSubview(view) }
        welcome.translatesAutoresizingMaskIntoConstraints = false; stage.addSubview(welcome)
        NSLayoutConstraint.activate([welcome.centerXAnchor.constraint(equalTo: stage.centerXAnchor), welcome.centerYAnchor.constraint(equalTo: stage.centerYAnchor)])

        StudioStyle.surface(stageHeader, color: NSColor.black.withAlphaComponent(0.82), radius: 16)
        stageHeader.translatesAutoresizingMaskIntoConstraints = false; stage.addSubview(stageHeader)
        let libraryButton = button("Library", #selector(libraryShortcut)); StudioStyle.decorate(libraryButton, symbol: "music.note.list")
        let source = button("Add source", #selector(addSource)); StudioStyle.decorate(source, symbol: "plus")
        let pipeline = button("Jobs", #selector(workflowShortcut)); StudioStyle.decorate(pipeline, symbol: "waveform.path")
        let remoteButton = button("iPad remote", #selector(openRemote)); StudioStyle.decorate(remoteButton, symbol: "ipad")
        let devices = button("", #selector(devicesShortcut)); StudioStyle.decorate(devices, symbol: "gearshape"); devices.setAccessibilityLabel("Devices")
        let full = button("", #selector(stageFullscreen)); StudioStyle.decorate(full, symbol: "arrow.up.left.and.arrow.down.right"); full.setAccessibilityLabel("Full screen")
        let mix = button("Mixer", #selector(mixerShortcut)); StudioStyle.decorate(mix, symbol: "slider.horizontal.3")
        let header = StudioStyle.stack([libraryButton, source, NSView(), pipeline, remoteButton, devices, full, mix], spacing: 8)
        StudioStyle.pin(header, to: stageHeader, inset: 10)
        NSLayoutConstraint.activate([stageHeader.topAnchor.constraint(equalTo: stage.safeAreaLayoutGuide.topAnchor, constant: 12), stageHeader.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 16), stageHeader.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -16), stageHeader.heightAnchor.constraint(equalToConstant: 58)])

        stageTransport = buildTransport()
        StudioStyle.surface(stageTransport, color: NSColor.black.withAlphaComponent(0.85), radius: 16)
        stageTransport.translatesAutoresizingMaskIntoConstraints = false; stage.addSubview(stageTransport)
        NSLayoutConstraint.activate([stageTransport.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 16), stageTransport.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -16), stageTransport.bottomAnchor.constraint(equalTo: stage.bottomAnchor, constant: -14), stageTransport.heightAnchor.constraint(equalToConstant: 108)])
        songTitle.font = .systemFont(ofSize: 16, weight: .semibold)
        let titleRow = StudioStyle.stack([songTitle, artistLabel, NSView(), status], spacing: 12)
        titleRow.translatesAutoresizingMaskIntoConstraints = false; stage.addSubview(titleRow)
        titleRow.identifier = NSUserInterfaceItemIdentifier("stage-title")
        NSLayoutConstraint.activate([titleRow.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 30), titleRow.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -30), titleRow.bottomAnchor.constraint(equalTo: stageTransport.topAnchor, constant: -10)])
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        songTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        artistLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        buildControls()
        videoButton.title = "Present video on selected display"; videoButton.target = self; videoButton.action = #selector(toggleVideoWindow)
        StudioStyle.decorate(videoButton, symbol: "display.2")
        devicesPage.addArrangedSubview(videoButton)
        mixerPage.orientation = .vertical; mixerPage.alignment = .leading; mixerPage.spacing = 18
        mixerPage.edgeInsets = NSEdgeInsets(top: 24, left: 20, bottom: 24, right: 20)
        let reset = button("Reset", #selector(resetMix)); StudioStyle.decorate(reset, symbol: "arrow.counterclockwise")
        let heading = StudioStyle.stack([StudioStyle.label("Mixer", size: 25, weight: .bold), NSView(), reset])
        mixerPage.addArrangedSubview(heading); StudioStyle.fillWidth(heading, in: mixerPage)
        mixerPage.addArrangedSubview(StudioStyle.label("1–6 focus · ↑↓ level · M mute · S solo", size: 11, color: StudioStyle.muted))
        stemRows.orientation = .vertical; stemRows.alignment = .leading; stemRows.spacing = 10
        mixerPage.addArrangedSubview(stemRows); StudioStyle.fillWidth(stemRows, in: mixerPage)
        let hint = StudioStyle.label("Mix from your iPad at shizzle.systems/remote", size: 11, color: StudioStyle.muted)
        mixerPage.addArrangedSubview(hint)
        pages = [scrollPage(mixerPage), libraryPopover.view, dashboard.view, scrollPage(devicesPage)]
        drawerHost.translatesAutoresizingMaskIntoConstraints = false; stage.addSubview(drawerHost)
        // A hidden host must not intercept clicks over the video.
        NSLayoutConstraint.activate([drawerHost.topAnchor.constraint(equalTo: stageHeader.bottomAnchor, constant: 8), drawerHost.bottomAnchor.constraint(equalTo: stageTransport.topAnchor, constant: -42), drawerHost.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 16), drawerHost.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -16)])
        for (index, page) in pages.enumerated() {
            let box = NSView(); StudioStyle.surface(box, color: StudioStyle.background.withAlphaComponent(0.97))
            box.translatesAutoresizingMaskIntoConstraints = false; drawerHost.addSubview(box)
            page.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(page)
            let close = button("Close", #selector(closeDrawer)); StudioStyle.decorate(close, symbol: "xmark")
            close.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(close)
            NSLayoutConstraint.activate([box.topAnchor.constraint(equalTo: drawerHost.topAnchor), box.bottomAnchor.constraint(equalTo: drawerHost.bottomAnchor), close.topAnchor.constraint(equalTo: box.topAnchor, constant: 8), close.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12), page.topAnchor.constraint(equalTo: close.bottomAnchor, constant: 4), page.bottomAnchor.constraint(equalTo: box.bottomAnchor), page.leadingAnchor.constraint(equalTo: box.leadingAnchor), page.trailingAnchor.constraint(equalTo: box.trailingAnchor)])
            if index == 0 || index == 1 {
                box.widthAnchor.constraint(equalToConstant: index == 0 ? 410 : 530).isActive = true
                (index == 0 ? box.trailingAnchor.constraint(equalTo: drawerHost.trailingAnchor) : box.leadingAnchor.constraint(equalTo: drawerHost.leadingAnchor)).isActive = true
            } else {
                box.leadingAnchor.constraint(equalTo: drawerHost.leadingAnchor).isActive = true
                box.trailingAnchor.constraint(equalTo: drawerHost.trailingAnchor).isActive = true
            }
            box.isHidden = true
        }
        drawerHost.isHidden = true
    }
    @objc func stageFullscreen() { window.toggleFullScreen(nil) }
    @objc func addSource() { closeDrawer(); sourceImport.show(on: window) }
    @objc func mixerShortcut() { drawer == "mixer" ? closeDrawer() : openDrawer("mixer", pinned: true) }
    @objc func navigate(_ sender: NSButton) { showPage(sender.tag) }
    func showPage(_ index: Int) {
        selectedPage = index
        if index == 0 { closeDrawer() }
        else { openDrawer(["none", "library", "jobs", "devices"][index], pinned: true) }
    }
    func openDrawer(_ name: String, pinned: Bool) {
        guard !pages.isEmpty else { return }
        closeDrawerTask?.cancel()
        if drawer == name { drawerPinned = drawerPinned || pinned; return }
        drawer = name; drawerPinned = pinned
        selectedPage = ["mixer": 0, "library": 1, "jobs": 2, "devices": 3][name] ?? 0
        for (i, box) in drawerHost.subviews.enumerated() { box.isHidden = i != selectedPage }
        drawerHost.isHidden = false
        if let box = drawerHost.subviews.first(where: { !$0.isHidden }), name == "library" || name == "mixer" {
            let slide = CABasicAnimation(keyPath: "transform.translation.x")
            slide.fromValue = name == "library" ? -36 : 36; slide.toValue = 0; slide.duration = 0.18
            box.layer?.add(slide, forKey: "drawer-reveal")
        }
        drawerHost.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in context.duration = 0.18; drawerHost.animator().alphaValue = 1 }
        revealControls()
        if selectedPage == 1 { libraryPopover.startRefreshing() } else { libraryPopover.stopRefreshing() }
        if selectedPage == 2 { dashboard.start() } else { dashboard.stop() }
    }
    @objc func closeDrawer() {
        closeDrawerTask?.cancel(); drawer = "none"; drawerPinned = false; selectedPage = 0
        drawerHost.isHidden = true
        dashboard?.stop()
        libraryPopover?.stopRefreshing()
        // Never retain keyboard focus inside an invisible drawer.
        if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: drawerHost) { window.makeFirstResponder(window.contentView) }
        revealControls()
    }
    func scheduleDrawerClose() {
        guard !drawerPinned, drawer != "none" else { return }
        closeDrawerTask?.cancel()
        closeDrawerTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            guard let self, !self.drawerPinned else { return }; self.closeDrawer()
        }
    }
    func stagePointer(_ point: NSPoint) {
        keyboardControlsActive = false
        revealControls()
        guard window.attachedSheet == nil else { return }
        let central = point.y > 160 && point.y < stage.bounds.height - 110
        if central && point.x < 28 { openDrawer("library", pinned: false) }
        else if central && point.x > stage.bounds.width - 28 { openDrawer("mixer", pinned: false) }
        else if drawer != "none", let box = drawerHost.subviews.first(where: { !$0.isHidden }), box.convert(box.bounds, to: stage).contains(point) { closeDrawerTask?.cancel() }
        else { scheduleDrawerClose() }
    }
    func revealControls() {
        guard stageTransport != nil else { return }
        hideControlsTask?.cancel()
        setChromeVisible(true)
        hideControlsTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(2500)) } catch { return }
            guard let self, self.drawer == "none", self.window.attachedSheet == nil,
                  self.session?.player.rate != 0, self.session != nil,
                  NSEvent.pressedMouseButtons == 0 else { return }
            if self.keyboardControlsActive { return }
            self.setChromeVisible(false)
        }
    }
    func setChromeVisible(_ visible: Bool) {
        for view in [stageHeader, stageTransport, stage.subviews.first(where: { $0.identifier?.rawValue == "stage-title" })].compactMap({ $0 }) {
            view.isHidden = !visible
        }
    }
    func showRemoteGuide() {
        let alert = NSAlert(); alert.messageText = "Mix from your iPad"
        alert.informativeText = "Open shizzle.systems/remote in Safari on your iPad and sign in with the same Shizzle passcode. Leave this Mac app open. Stem levels, mute, solo and master volume stay in sync.\n\n" + remoteStatus.stringValue
        let stack = StudioStyle.stack([], vertical: true, spacing: 12); stack.alignment = .centerX
        let url = "https://shizzle.systems/remote"
        if let filter = CIFilter(name: "CIQRCodeGenerator") {
            filter.setValue(Data(url.utf8), forKey: "inputMessage")
            if let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)), let cg = CIContext().createCGImage(output, from: output.extent) {
                let qr = NSImageView(image: NSImage(cgImage: cg, size: NSSize(width: 180, height: 180)))
                qr.widthAnchor.constraint(equalToConstant: 180).isActive = true; qr.heightAnchor.constraint(equalToConstant: 180).isActive = true
                stack.addArrangedSubview(qr)
            }
        }
        let address = StudioStyle.label(url, size: 14, weight: .medium); address.isSelectable = true; stack.addArrangedSubview(address)
        stack.frame = NSRect(x: 0, y: 0, width: 360, height: 220); alert.accessoryView = stack
        alert.addButton(withTitle: "Done"); alert.addButton(withTitle: "Open on this Mac")
        alert.beginSheetModal(for: window) { response in if response == .alertSecondButtonReturn { NSWorkspace.shared.open(URL(string: url)!) } }
    }
}
