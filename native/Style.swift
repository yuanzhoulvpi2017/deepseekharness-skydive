import AppKit

enum SkydiveStyle {
    static let background = NSColor(srgbRed: 0.045, green: 0.115, blue: 0.122, alpha: 0.98)
    static let mint = NSColor(srgbRed: 0.42, green: 0.95, blue: 0.80, alpha: 1)
    static let secondary = NSColor(srgbRed: 0.71, green: 0.81, blue: 0.81, alpha: 1)

    static func style(_ button: NSButton, symbol: String, hint: String) {
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 15
        button.layer?.cornerCurve = .continuous
        button.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.contentTintColor = .white
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)
        button.imageHugsTitle = true
        button.imagePosition = button.title.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = hint
        button.setAccessibilityLabel(hint)
    }
}

final class SkySurface: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let r: CGFloat = 23
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6), xRadius: r, yRadius: r)
        NSGradient(colors: [
            NSColor(srgbRed: 0.10, green: 0.25, blue: 0.26, alpha: 0.99),
            NSColor(srgbRed: 0.061, green: 0.087, blue: 0.125, alpha: 0.99),
            NSColor(srgbRed: 0.119, green: 0.12, blue: 0.20, alpha: 0.99)
        ])?.draw(in: outline, angle: -18)
        NSColor.white.withAlphaComponent(0.22).setStroke()
        outline.stroke()
    }
}
