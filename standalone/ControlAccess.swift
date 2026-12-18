import AppKit
import ApplicationServices

enum ControlAccess {
    static let settings = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    static let file = Bundle.main.bundleURL
    static var appName: String { file.deletingPathExtension().lastPathComponent }
    static var pane: String {
        if #available(macOS 27, *) { return "设备控制和数据访问" }
        return "辅助功能"
    }

    static func isSetupCommand(_ text: String) -> Bool {
        ["检查控制权限","设置控制权限","打开辅助功能设置","打开设备控制和数据访问","检查辅助功能权限"].contains(Local.normalize(text))
    }

    // Keep the original window identity without reading its contents or requiring screen capture.
    static func windowID(_ pid: pid_t) -> CGWindowID? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String:Any]]
        return list?.first {
            $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0
        }?[kCGWindowNumber as String] as? CGWindowID
    }

    @MainActor static func wait(seconds: Double = 300, interval: Double = 0.5,
                                granted: () -> Bool = { AXIsProcessTrusted() }) async throws {
        let clock = ContinuousClock()
        let end = clock.now.advanced(by:.seconds(seconds))
        while true {
            try Task.checkCancellation()
            if granted() { return }
            guard clock.now < end else { throw Issue("等待已结束。右键光球，点「控制权限」可重新设置。") }
            try await Task.sleep(for:.seconds(interval))
        }
    }

    @MainActor static func restore(_ app: NSRunningApplication, window: CGWindowID?) async throws {
        guard let window, !app.isTerminated else { throw Issue("控制权限已开启。原窗口不可用，任务已停止。") }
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
            throw Issue("控制权限已开启。原窗口已切换，为避免误操作，本轮已停止。")
        }
    }
}

// Only visible during setup. The file button always points to this running copy.
final class ControlAccessRow: NSView {
    override init(frame: NSRect) {
        super.init(frame:frame)
        let reveal = NSButton(title:"  在访达中显示 " + ControlAccess.file.lastPathComponent, target:self, action:#selector(locate))
        let icon = NSWorkspace.shared.icon(forFile:ControlAccess.file.path)
        icon.size = NSSize(width:20,height:20)
        SkydiveStyle.style(reveal,image:icon,hint:"在访达中选中正在运行的应用，可拖入权限列表")
        reveal.frame = NSRect(x:0,y:0,width:238,height:32)
        let reopen = NSButton(title:"  重新打开设置",target:self,action:#selector(openSettings))
        SkydiveStyle.style(reopen,symbol:"arrow.up.right.square",hint:"打开 macOS「" + ControlAccess.pane + "」")
        reopen.frame = NSRect(x:418,y:0,width:142,height:32)
        addSubview(reveal)
        addSubview(reopen)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func locate() { NSWorkspace.shared.activateFileViewerSelecting([ControlAccess.file]) }
    @objc private func openSettings() { NSWorkspace.shared.open(ControlAccess.settings) }
}
