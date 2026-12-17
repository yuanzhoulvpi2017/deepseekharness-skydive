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

// A local level envelope drives the waves. No microphone samples leave Dictation.
final class ActivityOrb: NSView {
    enum State { case hidden, listening, running }
    private(set) var state = State.hidden
    private(set) var amplitude: CGFloat = 0
    private var target: CGFloat = 0
    private var lastSample: TimeInterval = 0
    private var timer: Timer?
    private var phase: CGFloat = 0
    private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func display(_ next: State) {
        isHidden = next == .hidden
        guard state != next else { return }
        state = next
        timer?.invalidate()
        timer = nil
        target = 0
        amplitude = 0
        phase = 0
        needsDisplay = true
        if state == .running { animate() }
    }

    func sample(_ level: CGFloat) {
        guard state == .listening else { return }
        lastSample = ProcessInfo.processInfo.systemUptime
        target = level
        if reduced {
            amplitude = level
            needsDisplay = true
        } else if level > 0 { animate() }
    }

    private func animate() {
        guard timer == nil, !reduced else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0/30, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if ProcessInfo.processInfo.systemUptime - self.lastSample > 0.18 { self.target = 0 }
            self.amplitude += (self.target - self.amplitude) * (self.target > self.amplitude ? 0.58 : 0.21)
            self.phase += 0.22
            if self.reduced || (self.state == .listening && self.amplitude < 0.01 && self.target == 0) {
                timer.invalidate()
                self.timer = nil
            }
            self.needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let c = bounds.midX
        let center = NSPoint(x:c,y:c)
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
        NSGradient(colors: [.systemIndigo, SkydiveStyle.background, .systemPurple])?.draw(in: circle, angle: 65)
        if state == .running {
            for (index, color) in [NSColor.cyan, .systemPink, SkydiveStyle.mint].enumerated() {
                let arc = NSBezierPath()
                let a = CGFloat(index * 120) - phase * 180 / .pi
                arc.appendArc(withCenter: center, radius: c-2, startAngle: a, endAngle: a+89)
                arc.lineWidth = 2.4
                arc.lineCapStyle = .round
                color.setStroke()
                arc.stroke()
            }
            SkydiveStyle.mint.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx:c-2,dy:c-2)).fill()
            return
        }
        SkydiveStyle.mint.withAlphaComponent(0.6 + 0.4 * amplitude).setStroke()
        circle.stroke()
        for (i, color) in [NSColor.systemPink, .cyan, .white].enumerated() {
            let wave = NSBezierPath()
            for j in 0...48 {
                let t = CGFloat(j)/48
                let angle = t * 2 * .pi + phase + CGFloat(i) * 2.1
                let y = (1.4 + amplitude * (c-5)) * sin(.pi*t) * sin(angle)
                let point = NSPoint(x: 3+t*(bounds.width-6), y:c+y)
                if j == 0 { wave.move(to:point) } else { wave.line(to:point) }
            }
            wave.lineWidth = i == 2 ? 1.4 : 2
            color.setStroke()
            wave.stroke()
        }
    }
}
