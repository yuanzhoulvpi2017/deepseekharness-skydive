import AppKit

// Keep the captured preview as a fallback when a live marker would be ambiguous.
final class Guidance {
    private let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 448, height: 326),
                                styleMask: [.nonactivatingPanel, .titled, .closable],
                                backing: .buffered, defer: false)
    private let preview = NSImageView(frame: NSRect(x: 8, y: 78, width: 432, height: 240))
    private let caption = NSTextField(wrappingLabelWithString: "")
    private let marker = NSView(frame: NSRect(x: 0, y: 0, width: 24, height: 24))

    private let ring = NSPanel(contentRect: NSRect(x:0,y:0,width:48,height:48),
                               styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private var tracking: Timer?
    var pointing: Bool { ring.isVisible }
    var marked: Bool { !marker.isHidden }

    init() {
        ring.level = .floating
        ring.isOpaque = false
        ring.backgroundColor = .clear
        ring.ignoresMouseEvents = true
        ring.hidesOnDeactivate = false
        ring.hasShadow = false
        ring.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        ring.contentView = GuideRing(frame:ring.frame)
        window.title = "dsh-skydive · 看屏指导"
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        preview.imageScaling = .scaleProportionallyUpOrDown
        caption.frame = NSRect(x: 14, y: 6, width: 420, height: 66)
        caption.font = .systemFont(ofSize: 14)
        marker.wantsLayer = true
        marker.layer?.cornerRadius = 12
        marker.layer?.borderWidth = 3
        marker.layer?.borderColor = NSColor.systemOrange.cgColor
        marker.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.2).cgColor
        for view in [preview, caption, marker] { window.contentView?.addSubview(view) }
    }

    func show(_ image: NSImage, near panel: NSPanel) {
        clearRing()
        preview.image = image
        marker.isHidden = true
        caption.stringValue = "正在查看所选窗口…"
        if !window.isVisible {
            let frame = panel.frame
            let visible = panel.screen?.visibleFrame ?? frame
            let origin = NSPoint(x: min(frame.minX, visible.maxX - window.frame.width),
                                 y: max(visible.minY, frame.minY - window.frame.height - 6))
            window.setFrameOrigin(origin)
            window.orderFrontRegardless()
        }
    }

    func answer(_ data: [String: Any], windowID: CGWindowID? = nil, windowSize: CGSize = .zero) {
        clearRing()
        marker.isHidden = true
        caption.stringValue = data["hint"] as? String ?? ""
        caption.toolTip = caption.stringValue
        guard let x = data["x"] as? Double, let y = data["y"] as? Double,
              (0...1000).contains(x), (0...1000).contains(y), let size = preview.image?.size else { return }
        let scale = min(preview.frame.width / size.width, preview.frame.height / size.height)
        marker.setFrameOrigin(NSPoint(x: preview.frame.midX + (x / 1000 - 0.5) * size.width * scale - 12,
                                      y: preview.frame.midY + (0.5 - y / 1000) * size.height * scale - 12))
        marker.isHidden = false
        guard let windowID, windowSize.height > 0, size.height > 0,
              abs(windowSize.width/windowSize.height - size.width/size.height) < 0.015 else { return }
        let target = GuideTarget(windowID:windowID, size:windowSize, point:CGPoint(x:x,y:y))
        guard position(target) else { return }
        let end = ProcessInfo.processInfo.systemUptime + 6
        tracking = Timer.scheduledTimer(withTimeInterval:0.15, repeats:true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if !self.window.isVisible || ProcessInfo.processInfo.systemUptime >= end || !self.position(target) {
                self.clearRing()
            }
        }
    }

    private func position(_ target: GuideTarget) -> Bool {
        guard let point = target.visiblePoint(excluding:ring.windowNumber) else { return false }
        ring.setFrameOrigin(NSPoint(x:point.x-24,y:point.y-24))
        if !ring.isVisible { ring.orderFrontRegardless() }
        return true
    }

    func clearRing() {
        tracking?.invalidate()
        tracking = nil
        ring.orderOut(nil)
    }

    func hide() {
        clearRing()
        window.orderOut(nil)
        preview.image = nil
    }
}

// Draw only over the selected, unobstructed window. Quartz uses a top-left origin.
struct GuideTarget {
    let windowID: CGWindowID
    let size: CGSize
    let point: CGPoint

    static func location(window: CGRect, point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: window.minX + window.width * point.x / 1000,
                y: primaryHeight - window.minY - window.height * point.y / 1000)
    }

    func visiblePoint(excluding overlay: Int) -> CGPoint? {
        guard let primary = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        var covers = [CGRect]()
        for row in windows {
            guard let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  let id = row[kCGWindowNumber as String] as? CGWindowID else { continue }
            if Int(id) == overlay { continue }
            if id == windowID {
                guard abs(rect.width - size.width) < 2, abs(rect.height - size.height) < 2 else { return nil }
                let p = Self.location(window:rect, point:point, primaryHeight:primary.frame.height)
                let quartz = CGPoint(x:p.x, y:primary.frame.height-p.y)
                return covers.contains(where: { $0.contains(quartz) }) ? nil : p
            }
            // System overlays (including the full-screen Dock layer) sit above our ring.
            let layer = row[kCGWindowLayer as String] as? Int ?? 0
            if layer <= NSWindow.Level.floating.rawValue,
               (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 { covers.append(rect) }
        }
        return nil
    }
}

final class GuideRing: NSView {
    override func draw(_ dirtyRect: NSRect) {
        for (inset, width, color) in [(4.0, 7.0, NSColor.black.withAlphaComponent(0.5)),
                                      (4.0, 3.5, SkydiveStyle.mint)] {
            let path = NSBezierPath(ovalIn:bounds.insetBy(dx:inset,dy:inset))
            path.lineWidth = width
            color.setStroke()
            path.stroke()
        }
    }
}
