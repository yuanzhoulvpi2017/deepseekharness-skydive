import AppKit

enum PilotStyle {
    static let background = NSColor(srgbRed: 0.045, green: 0.115, blue: 0.122, alpha: 0.98)
    static let mint = NSColor(srgbRed: 0.42, green: 0.95, blue: 0.80, alpha: 1)
    static let secondary = NSColor(srgbRed: 0.71, green: 0.81, blue: 0.81, alpha: 1)

    static func style(_ button: NSButton, symbol: String, hint: String) {
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 9
        button.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.contentTintColor = .white
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)
        button.imageHugsTitle = true
        button.imagePosition = button.title.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = hint
        button.setAccessibilityLabel(hint)
    }
}

final class VoiceMeter: NSView {
    var samples = Array(repeating: CGFloat(0), count: 13)
    func push(_ value: CGFloat) {
        samples.removeFirst()
        samples.append(min(1, value))
        needsDisplay = true
    }
    func clear() {
        samples = samples.map { _ in 0 }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        PilotStyle.mint.setFill()
        for (i, value) in samples.enumerated() {
            let height = 3 + value * 17
            let rect = NSRect(x: CGFloat(i * 5), y: bounds.midY - height / 2, width: 3, height: height)
            NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}
