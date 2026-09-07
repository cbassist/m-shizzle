import AppKit
import AVKit

@MainActor
enum PlayerScreens {
    static func id(_ screen: NSScreen) -> String {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return screen.localizedName }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static func find(_ id: String?) -> NSScreen? {
        NSScreen.screens.first { self.id($0) == id }
    }

    static func move(_ window: NSWindow, to screen: NSScreen) {
        let available = screen.visibleFrame
        let size = NSSize(width: min(window.frame.width, available.width), height: min(window.frame.height, available.height))
        window.setFrame(NSRect(x: available.midX - size.width / 2,
            y: available.midY - size.height / 2, width: size.width, height: size.height), display: true)
    }
}

@MainActor
final class VideoWindow: NSWindow {
    var onExit: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onExit?() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onExit?() } else { super.keyDown(with: event) }
    }
}

// Move the existing view, keeping the same AVPlayer and composition timeline.
// A borderless window fills the chosen display without moving the mixer into
// a macOS full-screen Space or changing global display/Spaces preferences.
@MainActor
final class VideoPresentation {
    let video: AVPlayerView
    let preview: NSView
    private(set) var window: VideoWindow?
    private(set) var screenID: String?
    var onExit: (() -> Void)?
    var isPresented: Bool { window != nil }

    init(video: AVPlayerView, preview: NSView) {
        self.video = video
        self.preview = preview
        attachPreview()
    }

    private func attachPreview() {
        video.removeFromSuperview()
        video.translatesAutoresizingMaskIntoConstraints = true
        video.autoresizingMask = [.width, .height]
        video.frame = preview.bounds
        preview.addSubview(video)
        preview.isHidden = false
    }

    func show(on screen: NSScreen) {
        if window == nil {
            let target = VideoWindow(contentRect: screen.frame, styleMask: .borderless,
                backing: .buffered, defer: false)
            target.isReleasedWhenClosed = false
            target.backgroundColor = .black
            target.hasShadow = false
            target.level = .floating
            target.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            target.onExit = { [weak self] in self?.onExit?() }
            video.removeFromSuperview()
            target.contentView = video
            preview.isHidden = true
            window = target
        }
        screenID = PlayerScreens.id(screen)
        video.controlsStyle = .none
        window?.title = "Shizzle — Video · \(screen.localizedName)"
        window?.setFrame(screen.frame, display: true)
        window?.orderFront(nil)
    }

    func restore() {
        window?.contentView = NSView()
        window?.orderOut(nil)
        window?.close()
        window = nil
        screenID = nil
        attachPreview()
    }
}
