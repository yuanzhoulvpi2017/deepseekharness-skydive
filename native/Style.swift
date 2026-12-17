import AppKit

enum SkydiveStyle {
    static let background = NSColor(srgbRed: 0.045, green: 0.115, blue: 0.122, alpha: 0.98)
    static let mint = NSColor(srgbRed: 0.42, green: 0.95, blue: 0.80, alpha: 1)
    static let secondary = NSColor(srgbRed: 0.71, green: 0.81, blue: 0.81, alpha: 1)

    static func style(_ button: NSButton, symbol: String, hint: String) {
        style(button, image: NSImage(systemSymbolName: symbol, accessibilityDescription: hint), hint: hint)
    }

    static let orb = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { bounds in
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        NSGradient(colors: [.cyan, .systemBlue, .systemPurple, .systemPink])?.draw(in: circle, angle: 55)
        NSColor.white.withAlphaComponent(0.6).setStroke()
        circle.stroke()
        for (angle, color) in [(-32.0, NSColor.cyan), (32.0, NSColor.systemPink)] {
            let wave = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 7.5, width: 21, height: 9))
            var turn = AffineTransform()
            turn.translate(x: 12, y: 12)
            turn.rotate(byDegrees: angle)
            turn.translate(x: -12, y: -12)
            wave.transform(using: turn)
            NSGradient(colors: [color, .white, color])?.draw(in: wave, angle: angle)
            NSColor.white.withAlphaComponent(0.72).setStroke()
            wave.lineWidth = 0.65
            wave.stroke()
        }
        return true
    }

    static func style(_ button: NSButton, image: NSImage?, hint: String) {
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 15
        button.layer?.cornerCurve = .continuous
        button.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.contentTintColor = .white
        button.image = image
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
