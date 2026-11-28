import AppKit

@MainActor
final class StudioStemSlider: NSSlider {
    var onFocus: () -> Void = {}
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocus() }
        return accepted
    }
}

@MainActor
extension AppDelegate {
    func stemSliders() -> [NSSlider] {
        stemRows.arrangedSubviews.flatMap { $0.subviews.compactMap { $0 as? NSSlider } }.sorted { $0.tag < $1.tag }
    }
    func connectStemKeyViews() {
        let sliders = stemSliders()
        // Tab moves directly through the six channel faders. M/S operate their
        // toggles, which also remain independently accessible to assistive tools.
        for (i, slider) in sliders.enumerated() { slider.nextKeyView = i + 1 < sliders.count ? sliders[i + 1] : masterSlider }
        masterSlider.nextKeyView = playButton
    }
    func highlightStem(_ index: Int) {
        for (i, row) in stemRows.arrangedSubviews.enumerated() {
            row.layer?.borderWidth = i == index ? 2 : 1
            row.layer?.borderColor = (i == index ? StudioStyle.accent : NSColor.white.withAlphaComponent(0.045)).cgColor
        }
    }
    func focusStem(_ index: Int) {
        guard session != nil, !loadingPackage else { return }
        showPage(0)
        openDrawer("mixer", pinned: true)
        guard let slider = stemSliders().first(where: { $0.tag == index }) else { return }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(slider)
        slider.scrollToVisible(slider.bounds)
        highlightStem(index)
    }
    func focusedStem(_ event: NSEvent) -> Int? {
        guard event.window === window, selectedPage == 0 else { return nil }
        var view = window.firstResponder as? NSView
        while let current = view {
            if let name = current.identifier?.rawValue, name.hasPrefix("stem-"), let index = Int(name.dropFirst(5)) { return index }
            view = current.superview
        }
        return nil
    }
    func handleKeyboard(_ event: NSEvent) -> Bool {
        guard event.window === window || event.window === presentation?.window,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              !(event.window?.firstResponder is NSTextView),
              !(event.window?.firstResponder is NSTextField) else { return false }
        keyboardControlsActive = true
        revealControls()
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if let number = Int(key), (1...6).contains(number), !event.isARepeat { focusStem(number - 1); return true }
        if let index = focusedStem(event), let session, !loadingPackage {
            if event.keyCode == 123 || event.keyCode == 124 {
                focusStem((index + (event.keyCode == 123 ? 5 : 1)) % 6); return true
            }
            if event.keyCode == 125 || event.keyCode == 126 {
                let step: Float = event.modifierFlags.contains(.shift) ? 0.01 : 0.05
                session.faders[index] = max(0, min(1, session.faders[index] + (event.keyCode == 126 ? step : -step)))
                session.updateMix(); syncMixControls(); remote.publish(); return true
            }
            if !event.isARepeat && (key == "m" || (event.keyCode == 49 && window.firstResponder is NSSlider)) {
                session.muted[index].toggle(); session.updateMix(); syncMixControls(); remote.publish(); return true
            }
            if key == "s", !event.isARepeat {
                session.solos[index].toggle(); session.updateMix(); syncMixControls(); remote.publish(); return true
            }
            if event.keyCode == 53 {
                closeDrawer()
                window.makeFirstResponder(window.contentView)
                for row in stemRows.arrangedSubviews { row.layer?.borderWidth = 1; row.layer?.borderColor = NSColor.white.withAlphaComponent(0.045).cgColor }
                return true
            }
        }
        if event.keyCode == 53, drawer != "none" { closeDrawer(); return true }
        if key == "l" { libraryShortcut(); return true }
        if key == "m" { openDrawer("mixer", pinned: true); return true }
        if key == "/" { addSource(); return true }
        if event.keyCode == 49, !event.isARepeat {
            if let button = event.window?.firstResponder as? NSButton { button.performClick(nil) }
            else if event.window?.firstResponder is NSPopUpButton { return false }
            else { togglePlay() }
            return true
        }
        return false
    }
    @objc func workflowShortcut() { showPage(2) }
    @objc func devicesShortcut() { showPage(3) }
    @objc func searchLibrary() { showPage(1); libraryPopover.focusSearch() }
    @objc func libraryShortcut() { showPage(1); window.makeFirstResponder(libraryPopover.table) }
    @objc func showShortcuts() {
        let alert = NSAlert()
        alert.messageText = "Leave the mouse behind."
        alert.informativeText = "Keyboard controls stay on this Mac. The tablet remote works alongside them."
        let guide = StudioStyle.stack([], vertical: true, spacing: 12)
        guide.frame = NSRect(x: 0, y: 0, width: 470, height: 340)
        for (keys, action) in [
            ("⌘L / ⌘F", "Library / search songs"), ("↑ ↓ / Return", "Browse library / load selected song"),
            ("1 – 6", "Focus a stem"), ("← → / Tab", "Move between stems / next control"),
            ("↑ ↓ / Shift + ↑ ↓", "Stem level ±5% / fine adjustment ±1%"),
            ("M / Space", "Mute focused stem"), ("S", "Solo focused stem"),
            ("Esc", "Leave stem controls / return video"),
            ("Space / ⌘P", "Play or pause; ⌘P works from any control"),
            ("⌘0 / ⌘R", "Reset stem mix / restart song"),
            ("⌘2 / ⌘1", "Present video / bring it back"),
            ("⌘3 / ⌘4", "Workflow / devices")
        ] {
            let key = StudioStyle.label(keys, size: 12, weight: .semibold, color: StudioStyle.accent)
            key.widthAnchor.constraint(equalToConstant: 145).isActive = true
            guide.addArrangedSubview(StudioStyle.stack([key, StudioStyle.label(action, size: 12)], spacing: 10))
        }
        alert.accessoryView = guide
        alert.addButton(withTitle: "Got it")
        alert.beginSheetModal(for: window)
    }
}
