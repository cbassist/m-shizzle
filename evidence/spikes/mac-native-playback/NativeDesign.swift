import AppKit

@MainActor
enum StudioStyle {
    static let background = NSColor(srgbRed: 0.055, green: 0.068, blue: 0.079, alpha: 1)
    static let sidebar = NSColor(srgbRed: 0.071, green: 0.086, blue: 0.098, alpha: 1)
    static let panel = NSColor(srgbRed: 0.102, green: 0.122, blue: 0.137, alpha: 1)
    static let accent = NSColor(srgbRed: 0.55, green: 0.94, blue: 0.77, alpha: 1)
    static let muted = NSColor(srgbRed: 0.57, green: 0.63, blue: 0.65, alpha: 1)
    static let ink = NSColor(srgbRed: 0.94, green: 0.95, blue: 0.91, alpha: 1)
    static func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor? = nil) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color ?? ink
        field.lineBreakMode = .byTruncatingTail
        return field
    }
    static func stack(_ views: [NSView], vertical: Bool = false, spacing: CGFloat = 10) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .centerY
        stack.spacing = spacing
        return stack
    }
    static func surface(_ view: NSView, color: NSColor? = nil, radius: CGFloat = 14) {
        view.wantsLayer = true
        view.layer?.backgroundColor = (color ?? panel).cgColor
        view.layer?.cornerRadius = radius
        view.layer?.borderWidth = 1
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.045).cgColor
    }
    static func pin(_ child: NSView, to parent: NSView, inset: CGFloat = 0) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            child.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)])
    }
    static func icon(_ name: String, size: CGFloat = 18, color: NSColor? = nil) -> NSImageView {
        let image = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage())
        image.contentTintColor = color ?? accent
        image.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        return image
    }
    static func decorate(_ button: NSButton, symbol: String? = nil, prominent: Bool = false) {
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.font = .systemFont(ofSize: 12, weight: .semibold)
        if let symbol { button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil); button.imagePosition = .imageLeading }
        if prominent {
            button.bezelColor = accent
            button.contentTintColor = background
            button.attributedTitle = NSAttributedString(string: button.title, attributes: [.foregroundColor: background, .font: NSFont.systemFont(ofSize: 12, weight: .bold)])
        }
    }
    static func fillWidth(_ child: NSView, in stack: NSStackView) {
        child.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -(stack.edgeInsets.left + stack.edgeInsets.right)).isActive = true
    }
}

@MainActor
final class StudioNavigationButton: NSButton {
    var selected = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0, dy: 2)
        if selected {
            StudioStyle.accent.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
        }
        let tint = selected ? StudioStyle.accent : StudioStyle.muted
        if let image {
            let copy = image.copy() as! NSImage
            copy.isTemplate = true
            let view = NSImageView(frame: NSRect(x: 13, y: (bounds.height - 18) / 2, width: 18, height: 18))
            view.image = copy
            view.contentTintColor = tint
            // Draw SF Symbols with an explicit tint without changing the source image.
            copy.lockFocus(); tint.set(); NSRect(origin: .zero, size: copy.size).fill(using: .sourceAtop); copy.unlockFocus()
            copy.draw(in: view.frame)
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: selected ? .semibold : .medium), .foregroundColor: tint]
        let text = NSAttributedString(string: title, attributes: attributes)
        text.draw(at: NSPoint(x: 42, y: (bounds.height - text.size().height) / 2))
    }
}

@MainActor
final class StudioTableRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        StudioStyle.accent.withAlphaComponent(isEmphasized ? 0.16 : 0.09).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 2), xRadius: 8, yRadius: 8).fill()
        StudioStyle.accent.setFill()
        NSBezierPath(roundedRect: NSRect(x: 1, y: 10, width: 3, height: bounds.height - 20), xRadius: 1.5, yRadius: 1.5).fill()
    }
}
