import AppKit

enum Pen: Int, CaseIterable {
    case pencil, line, arrow, ellipse
    var symbol: String { ["pencil.tip", "line.diagonal", "arrow.up.right", "circle"][rawValue] }
    var title: String { ["自由画笔", "直线", "箭头", "圈选"][rawValue] }
}

struct Stroke {
    let pen: Pen
    let color: NSColor
    var points: [NSPoint]

    func draw() {
        guard let start = points.first, let end = points.last else { return }
        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: start)
        switch pen {
        case .pencil:
            for point in points.dropFirst() { path.line(to: point) }
        case .line:
            path.line(to: end)
        case .arrow:
            path.line(to: end)
            let angle = atan2(end.y - start.y, end.x - start.x)
            for offset in [-0.55, 0.55] {
                path.move(to: end)
                path.line(to: NSPoint(x: end.x - 15 * cos(angle + offset), y: end.y - 15 * sin(angle + offset)))
            }
        case .ellipse:
            path.appendOval(in: NSRect(x: min(start.x, end.x), y: min(start.y, end.y),
                                      width: abs(end.x - start.x), height: abs(end.y - start.y)))
        }
        NSColor.black.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 6
        path.stroke()
        color.setStroke()
        path.lineWidth = 3.5
        path.stroke()
    }
}

final class InkCanvas: NSView {
    var pen = Pen.arrow
    var color = NSColor.systemOrange
    private(set) var strokes: [Stroke] = []
    private var drawing = false
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    func begin(_ point: NSPoint) {
        strokes.append(Stroke(pen: pen, color: color, points: [point]))
        drawing = true
    }

    func extend(_ point: NSPoint) {
        guard drawing, !strokes.isEmpty else { return }
        let index = strokes.count - 1
        if strokes[index].pen != .pencil && strokes[index].points.count > 1 {
            strokes[index].points.removeLast()
        }
        strokes[index].points.append(point)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) { begin(convert(event.locationInWindow, from: nil)) }
    override func mouseDragged(with event: NSEvent) { extend(convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) { mouseDragged(with: event); drawing = false }
    override func draw(_ dirtyRect: NSRect) {
        // A completely transparent window passes clicks through to underlying apps.
        NSColor.black.withAlphaComponent(0.012).setFill()
        dirtyRect.fill(using: .copy)
        for stroke in strokes { stroke.draw() }
    }
    func undoStroke() {
        drawing = false
        _ = strokes.popLast()
        needsDisplay = true
    }
    func clear() {
        drawing = false
        strokes.removeAll()
        needsDisplay = true
    }
}

final class Ink: NSObject {
    let canvas = InkCanvas()
    private let layer = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private let palette = Panel(contentRect: NSRect(x: 0, y: 0, width: 426, height: 48),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var pens: [NSButton] = []
    private let colors: [NSColor] = [.systemOrange, .systemMint, .systemPink]
    private var escape: Any?
    var active: Bool { layer.isVisible }

    override init() {
        super.init()
        for window in [layer, palette] {
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.level = .floating
        }
        layer.hasShadow = false
        layer.contentView = canvas
        palette.isMovableByWindowBackground = true
        let bar = NSView(frame: NSRect(x: 0, y: 0, width: 426, height: 48))
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 16
        bar.layer?.backgroundColor = SkydiveStyle.background.cgColor
        palette.contentView = bar
        func item(_ name: String, _ title: String, _ selector: Selector, _ x: Int) -> NSButton {
            let button = NSButton(title: "", target: self, action: selector)
            button.frame = NSRect(x: x, y: 7, width: 34, height: 34)
            SkydiveStyle.style(button, symbol: name, hint: title)
            bar.addSubview(button)
            return button
        }
        for pen in Pen.allCases {
            let tool = item(pen.symbol, pen.title, #selector(selectPen), 9 + pen.rawValue * 40)
            tool.tag = pen.rawValue
            pens.append(tool)
        }
        for (index, color) in colors.enumerated() {
            let swatch = item("circle.fill", ["橙色","薄荷绿","粉色"][index], #selector(selectColor), 176 + 34 * index)
            swatch.tag = index
            swatch.contentTintColor = color
        }
        _ = item("arrow.uturn.backward", "撤销", #selector(undo), 290)
        _ = item("trash", "清空", #selector(clear), 332)
        _ = item("xmark", "退出画线", #selector(hide), 382)
        selectPen(pens[Pen.arrow.rawValue])
    }
    @objc private func selectColor(_ sender: NSButton) {
        canvas.color = colors[sender.tag]
        selectPen(pens[canvas.pen.rawValue])
    }
    @objc private func selectPen(_ sender: NSButton) {
        canvas.pen = Pen(rawValue: sender.tag) ?? .pencil
        for tool in pens {
            tool.contentTintColor = tool === sender ? canvas.color : .white
        }
    }
    @objc private func undo() { canvas.undoStroke() }
    @objc private func clear() { canvas.clear() }
    func respond(to command: String, near panel: NSPanel) -> Bool {
        let tools: [String: Pen] = [
            "开始画线": .pencil, "打开画笔": .pencil, "切换画笔": .pencil,
            "画直线": .line, "切换直线": .line, "画箭头": .arrow,
            "切换箭头": .arrow, "画圈": .ellipse, "切换圈选": .ellipse
        ]
        if let pen = tools[command] {
            selectPen(pens[pen.rawValue])
            if !active { show(near: panel) }
            return true
        }
        guard active else { return false }
        switch command {
        case "撤销", "撤销上一笔": undo()
        case "清空标注": clear()
        case "退出画线", "退出标注": hide()
        default: return false
        }
        return true
    }

    func show(near panel: NSPanel) {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        layer.setFrame(screen.frame, display: true)
        layer.orderFrontRegardless()
        let area = screen.visibleFrame
        palette.setFrameOrigin(NSPoint(x: area.midX - 213, y: area.maxY - 74))
        palette.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.hide(); return nil }
            if event.modifierFlags.contains(.command) && event.keyCode == 6 {
                self?.undo()
                return nil
            }
            return event
        }
    }
    @objc func hide() {
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
        palette.orderOut(nil)
        layer.orderOut(nil)
        canvas.clear()
    }
}
