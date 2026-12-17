import AppKit

enum SkydiveStyle {
    static let ink = NSColor(srgbRed: 0.14, green: 0.20, blue: 0.32, alpha: 1)
    static let secondary = NSColor(srgbRed: 0.31, green: 0.38, blue: 0.48, alpha: 1)
    static let accent = NSColor(srgbRed: 0.21, green: 0.37, blue: 0.69, alpha: 1)
    static let blue = NSColor(srgbRed: 0.27, green: 0.46, blue: 0.87, alpha: 1)
    static let sky = NSColor(srgbRed: 0.68, green: 0.81, blue: 0.99, alpha: 1)
    static let frost = NSColor(srgbRed: 0.91, green: 0.95, blue: 1, alpha: 1)
    static let control = accent.withAlphaComponent(0.085)

    static func style(_ button: NSButton, symbol: String, hint: String) {
        style(button, image: NSImage(systemSymbolName: symbol, accessibilityDescription: hint), hint: hint)
    }

    static let orb = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { bounds in
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        NSGradient(colors: [accent, blue, sky, frost])?.draw(in: circle, angle: 55)
        NSColor.white.withAlphaComponent(0.6).setStroke()
        circle.stroke()
        for (angle, color) in [(-32.0, sky), (32.0, frost)] {
            let wave = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 7.5, width: 21, height: 9))
            var turn = AffineTransform()
            turn.translate(x: 12, y: 12)
            turn.rotate(byDegrees: angle)
            turn.translate(x: -12, y: -12)
            wave.transform(using: turn)
            NSGradient(colors: [color.withAlphaComponent(0.15), NSColor.white.withAlphaComponent(0.55), color.withAlphaComponent(0.2)])?.draw(in: wave, angle: angle)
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
        button.layer?.backgroundColor = control.cgColor
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.contentTintColor = secondary
        button.image = image
        button.imageHugsTitle = true
        button.imagePosition = button.title.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = hint
        button.setAccessibilityLabel(hint)
    }
}

final class SkySurface: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        appearance = NSAppearance(named: .aqua)
        let effect: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.cornerRadius = 23
            glass.style = .regular
            effect = glass
        } else {
            let blur = NSVisualEffectView(frame: bounds)
            blur.blendingMode = .behindWindow
            blur.material = .popover
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.cornerRadius = 23
            blur.layer?.masksToBounds = true
            effect = blur
        }
        for view in [effect, SkyTint(frame: bounds)] {
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
    }
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
}

// Keep a legible blue-white surface even above a dark or highly detailed window.
private final class SkyTint: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 22.5, yRadius: 22.5)
        NSGradient(colors: [
            NSColor.white.withAlphaComponent(solid ? 1 : 0.70),
            SkydiveStyle.frost.withAlphaComponent(solid ? 1 : 0.52),
            NSColor(srgbRed: 0.83, green: 0.89, blue: 0.99, alpha: solid ? 1 : 0.58)
        ])?.draw(in: outline, angle: -21)
        NSColor.white.withAlphaComponent(0.88).setStroke()
        outline.stroke()
        SkydiveStyle.accent.withAlphaComponent(0.13).setStroke()
        outline.lineWidth = 0.5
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
        SkydiveStyle.control.setFill()
        circle.fill()
        if state == .running {
            for (index, color) in [SkydiveStyle.accent, SkydiveStyle.blue, SkydiveStyle.sky].enumerated() {
                let arc = NSBezierPath()
                let a = CGFloat(index * 120) - phase * 180 / .pi
                arc.appendArc(withCenter: center, radius: c-2, startAngle: a, endAngle: a+89)
                arc.lineWidth = 2.4
                arc.lineCapStyle = .round
                color.setStroke()
                arc.stroke()
            }
            SkydiveStyle.blue.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx:c-2,dy:c-2)).fill()
            return
        }
        NSGradient(colors: [SkydiveStyle.accent, SkydiveStyle.blue, SkydiveStyle.sky])?.draw(in: circle, angle: 65)
        NSColor.white.withAlphaComponent(0.8).setStroke()
        circle.stroke()
        for (i, color) in [SkydiveStyle.sky, SkydiveStyle.frost, .white].enumerated() {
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
