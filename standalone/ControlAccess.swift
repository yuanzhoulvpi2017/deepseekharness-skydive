import AppKit
import ApplicationServices

enum DesktopPermission {
    case control, screen

    var settings: URL {
        let page = self == .screen ? "ScreenCapture" : "Accessibility"
        return URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_" + page)!
    }

    var pane: String {
        if self == .screen { return "录屏与系统录音" }
        if #available(macOS 27, *) { return "设备控制和数据访问" }
        return "辅助功能"
    }

    var name: String { self == .screen ? "录屏权限" : "控制权限" }
    var granted: Bool { self == .screen ? CGPreflightScreenCaptureAccess() : AXIsProcessTrusted() }

    func instructions(opened: Bool) -> String {
        let destination = opened ? "系统设置的列表" : "系统设置 → 隐私与安全 → " + pane
        let tip = "把下方应用拖进" + destination + "。已在列表中？直接打开开关即可。"
        return self == .screen ? tip + "\n若系统要求重启，请按提示重启后重试。" : tip
    }

    static func requested(by text: String) -> Self? {
        switch Local.normalize(text) {
        case "检查控制权限","设置控制权限","打开辅助功能设置","打开设备控制和数据访问","检查辅助功能权限": return .control
        case "检查录屏权限","检查屏幕录制权限","设置录屏权限","打开屏幕录制设置": return .screen
        default: return nil
        }
    }
}

enum ControlAccess {
    static let file = Bundle.main.bundleURL
    static var appName: String { file.deletingPathExtension().lastPathComponent }

    // Keep the original window identity without reading its contents or requiring screen capture.
    static func windowID(_ pid: pid_t) -> CGWindowID? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String:Any]]
        return list?.first {
            $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0
        }?[kCGWindowNumber as String] as? CGWindowID
    }

    @MainActor static func wait(seconds: Double = 300, interval: Double = 0.5,
                                granted: () -> Bool) async throws {
        let clock = ContinuousClock()
        let end = clock.now.advanced(by:.seconds(seconds))
        while true {
            try Task.checkCancellation()
            if granted() { return }
            guard clock.now < end else { throw Issue("等待已结束，可从菜单栏光球重新检查权限。") }
            try await Task.sleep(for:.seconds(interval))
        }
    }

    @MainActor static func restore(_ app: NSRunningApplication, window: CGWindowID?) async throws {
        guard let window, !app.isTerminated else { throw Issue("权限已开启。原窗口不可用，任务已停止。") }
        let ws = NSWorkspace.shared
        if ws.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences" {
            _ = app.activate(options:[])
        }
        for _ in 0..<20 {
            try Task.checkCancellation()
            if ws.frontmostApplication == app { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        guard !app.isTerminated, ws.frontmostApplication == app, windowID(app.processIdentifier) == window else {
            throw Issue("权限已开启。原窗口已切换，为避免误操作，本轮已停止。")
        }
    }
}

// The drag exports the actual running .app, never a screenshot, bookmark or copied path.
final class AppFileDrag: NSView, NSDraggingSource {
    let file: URL
    private let icon: NSImage
    private var start: NSPoint?

    init(frame: NSRect, file: URL) {
        self.file = file
        icon = NSWorkspace.shared.icon(forFile:file.path)
        super.init(frame:frame)
        toolTip = "按住拖到系统设置的列表。单击可在访达中显示应用。"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("拖动 " + file.lastPathComponent)
        setAccessibilityHelp(toolTip)
    }
    required init?(coder:NSCoder) { fatalError() }

    override func draw(_ dirtyRect:NSRect) {
        let box = NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1), xRadius:14, yRadius:14)
        SkydiveStyle.control.setFill()
        box.fill()
        SkydiveStyle.accent.withAlphaComponent(0.52).setStroke()
        box.setLineDash([4,3],count:2,phase:0)
        box.stroke()
        icon.draw(in:NSRect(x:13,y:10,width:44,height:44))
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        (file.lastPathComponent as NSString).draw(in:NSRect(x:66,y:31,width:bounds.width-98,height:20),
            withAttributes:[.font:NSFont.systemFont(ofSize:15,weight:.semibold),.foregroundColor:SkydiveStyle.ink,.paragraphStyle:style])
        ("按住拖动" as NSString).draw(at:NSPoint(x:66,y:12),
            withAttributes:[.font:NSFont.systemFont(ofSize:12,weight:.medium),.foregroundColor:SkydiveStyle.accent])
        SkydiveStyle.secondary.withAlphaComponent(0.64).setFill()
        for x in [bounds.width-25, bounds.width-19] {
            for y in [25,31,37] { NSBezierPath(ovalIn:NSRect(x:x,y:CGFloat(y),width:3,height:3)).fill() }
        }
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.openHand) }

    override func mouseDown(with event:NSEvent) { start = event.locationInWindow }
    override func mouseDragged(with event:NSEvent) {
        guard let start, hypot(event.locationInWindow.x-start.x,event.locationInWindow.y-start.y) >= 3 else { return }
        self.start = nil
        let point = convert(event.locationInWindow,from:nil)
        let item = NSDraggingItem(pasteboardWriter:file as NSURL)
        item.setDraggingFrame(NSRect(x:point.x-24,y:point.y-24,width:48,height:48),contents:icon)
        beginDraggingSession(with:[item],event:event,source:self).animatesToStartingPositionsOnCancelOrFail = true
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy,.generic] : .copy
    }
    override func mouseUp(with event:NSEvent) {
        defer { start = nil }
        guard start != nil, bounds.contains(convert(event.locationInWindow,from:nil)) else { return }
        _ = accessibilityPerformPress()
    }
    override func accessibilityPerformPress() -> Bool {
        NSWorkspace.shared.activateFileViewerSelecting([file])
        return true
    }
}

final class ControlAccessRow: NSView {
    let permission: DesktopPermission
    init(_ permission:DesktopPermission, file:URL = ControlAccess.file) {
        self.permission = permission
        super.init(frame:NSRect(x:20,y:14,width:560,height:64))
        let drag = AppFileDrag(frame:NSRect(x:0,y:0,width:262,height:64), file:file)
        let arrow = NSImageView(frame:NSRect(x:284,y:20,width:26,height:24))
        arrow.image = NSImage(systemSymbolName:"arrow.right",accessibilityDescription:nil)
        arrow.contentTintColor = SkydiveStyle.accent
        let reopen = NSButton(title:"  " + permission.pane + "  ↗",target:self,action:#selector(openSettings))
        SkydiveStyle.style(reopen,symbol:"gearshape",hint:"重新打开系统设置「" + permission.pane + "」")
        reopen.frame = NSRect(x:332,y:10,width:228,height:44)
        reopen.font = .systemFont(ofSize:14,weight:.medium)
        reopen.contentTintColor = SkydiveStyle.accent
        addSubview(drag)
        addSubview(arrow)
        addSubview(reopen)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func openSettings() { NSWorkspace.shared.open(permission.settings) }
}
