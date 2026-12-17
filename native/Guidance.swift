import AppKit

// Mark the exact preview used for inference so a window move cannot shift the pointer.
final class Guidance {
    private let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 448, height: 326),
                                styleMask: [.nonactivatingPanel, .titled, .closable],
                                backing: .buffered, defer: false)
    private let preview = NSImageView(frame: NSRect(x: 8, y: 78, width: 432, height: 240))
    private let caption = NSTextField(wrappingLabelWithString: "")
    private let marker = NSView(frame: NSRect(x: 0, y: 0, width: 24, height: 24))

    var marked: Bool { !marker.isHidden }

    init() {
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

    func answer(_ data: [String: Any]) {
        caption.stringValue = data["hint"] as? String ?? ""
        caption.toolTip = caption.stringValue
        guard let x = data["x"] as? Double, let y = data["y"] as? Double,
              let size = preview.image?.size else { return }
        let scale = min(preview.frame.width / size.width, preview.frame.height / size.height)
        marker.setFrameOrigin(NSPoint(x: preview.frame.midX + (x / 1000 - 0.5) * size.width * scale - 12,
                                      y: preview.frame.midY + (0.5 - y / 1000) * size.height * scale - 12))
        marker.isHidden = false
    }

    func hide() {
        window.orderOut(nil)
        preview.image = nil
    }
}
