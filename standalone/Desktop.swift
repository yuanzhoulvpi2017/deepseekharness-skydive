import AppKit
import ApplicationServices

enum NavigationIssue: LocalizedError {
    case invalid
    var errorDescription: String? { "没有找到符合这次任务的可用网页，已停止访问。" }
    static let retry = "网页地址不完整或与用户要求不符，没有访问。只使用原始指令中的站名、网址或关键词，改用 visit 或 search。不要要求用户重输网址。"
}

enum Local {
    static let apps = [
        "计算器":"com.apple.calculator", "calculator":"com.apple.calculator",
        "浏览器":"", "默认浏览器":"", "safari":"com.apple.Safari","苹果浏览器":"com.apple.Safari",
        "谷歌浏览器":"com.google.Chrome", "chrome":"com.google.Chrome", "google chrome":"com.google.Chrome",
        "访达":"com.apple.finder","finder":"com.apple.finder","备忘录":"com.apple.Notes",
        "日历":"com.apple.iCal","邮件":"com.apple.mail","地图":"com.apple.Maps",
        "文本编辑":"com.apple.TextEdit","系统设置":"com.apple.systempreferences",
        "音乐":"com.apple.Music","预览":"com.apple.Preview","提醒事项":"com.apple.reminders",
        "微信":"com.tencent.xinWeChat","网易云音乐":"com.netease.163music"
    ]
    static func normalize(_ text:String) -> String {
        text.lowercased().trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
    }
    static func requested(_ name:String, in task:String) -> Bool {
        guard let bundle = apps[normalize(name)] else { return false }
        return apps.contains { $0.value == bundle && task.localizedCaseInsensitiveContains($0.key) }
    }

    static func launchName(_ text:String) -> String? {
        let cmd = normalize(text)
        for prefix in ["请帮我打开","帮我打开","给我打开","请打开","打开","启动","切换到","open "] where cmd.hasPrefix(prefix) {
            let name = normalize(String(cmd.dropFirst(prefix.count)))
            return apps[name] == nil ? nil : name
        }
        return nil
    }
    static func search(_ text:String) -> URL? {
        let cmd = text.trimmingCharacters(in:.whitespacesAndNewlines)
        for prefix in ["百度搜索","搜索","搜一下","帮我搜一下","用浏览器搜索","打开浏览器搜索","帮我打开浏览器搜索","打开浏览器查一下"] where cmd.hasPrefix(prefix) {
            let query = String(cmd.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
            guard !query.isEmpty else { return nil }
            var url = URLComponents(string:"https://www.baidu.com/s")
            url?.queryItems = [URLQueryItem(name:"wd",value:query)]
            return url?.url
        }
        return nil
    }
    // A model cannot turn page contents into a search query.
    static func keywordSearch(_ text:String, task:String) -> URL? {
        let query = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 120, !query.contains(where: \.isNewline),
              !query.contains("://"), !query.contains("@"), task.localizedCaseInsensitiveContains(query) else { return nil }
        if let site = WebRoute.webURL("www.bilibili.com"), WebRoute.mentions(site, in:task) {
            guard let route = WebRoute.parse("在B站搜索" + query), route.url.host == "search.bilibili.com" else { return nil }
            return route.url
        }
        return search("搜索" + query)
    }

    static func browserName(_ app: NSRunningApplication) -> String? {
        ["chrome", "safari"].first { apps[$0] == app.bundleIdentifier }
    }

    @MainActor static func browse(_ url: URL, browser: String?) async throws -> NSRunningApplication {
        let ws = NSWorkspace.shared
        let name = normalize(browser ?? "浏览器")
        guard let bundle = apps[name], ["", "com.google.Chrome", "com.apple.Safari"].contains(bundle) else {
            throw Issue("不支持此浏览器")
        }
        let location = bundle.isEmpty ? ws.urlForApplication(toOpen:URL(string:"https://example.com")!) :
            ws.urlForApplication(withBundleIdentifier:bundle)
        guard let location else { throw Issue("未找到指定的浏览器") }
        try Task.checkCancellation()
        return try await ws.open([url], withApplicationAt:location, configuration:NSWorkspace.OpenConfiguration())
    }

    @MainActor static func open(_ name:String) async throws -> NSRunningApplication {
        guard let bundle = apps[normalize(name)] else { throw Issue("未找到可直接启动的应用「\(name)」") }
        let ws = NSWorkspace.shared
        let location = bundle.isEmpty ? ws.urlForApplication(toOpen:URL(string:"https://example.com")!) :
            ws.urlForApplication(withBundleIdentifier:bundle)
        guard let location else { throw Issue("没有找到「\(name)」，请检查是否已安装") }
        try Task.checkCancellation()
        return try await ws.openApplication(at:location,configuration:NSWorkspace.OpenConfiguration())
    }
}

// Keep live AX references off the UI thread. Never accept a coordinate or an
// arbitrary AX action from the model. A new snapshot invalidates previous IDs.
actor Desktop {
    private struct Entry {
        let element: AXUIElement
        let label: String
        let role: String
    }
    private var entries = [Int:Entry]()
    private var serial = 0
    private var window: AXUIElement?
    private var owner: AXUIElement?

    private func attr(_ node:AXUIElement,_ key:String) -> CFTypeRef? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(node,key as CFString,&value) == .success else { return nil }
        return value
    }
    private func string(_ node:AXUIElement,_ key:String) -> String {
        guard let s = attr(node,key) as? String else { return "" }
        return String(s.prefix(120)).replacingOccurrences(of:"\n",with:" ")
    }
    private func label(_ node:AXUIElement) -> String {
        for key in ["AXTitle","AXDescription","AXValue","AXPlaceholderValue"] {
            let s = string(node,key)
            if !s.isEmpty { return s }
        }
        return ""
    }
    private func focused(_ app:AXUIElement) -> AXUIElement? {
        guard let value = attr(app,"AXFocusedWindow") ?? attr(app,"AXMainWindow"),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    func snapshot(pid:pid_t) throws -> String {
        guard AXIsProcessTrusted() else { throw Issue("控制权限已变化，请右键菜单栏光球，点「控制权限」。") }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.35)
        guard let root = focused(app) else { throw Issue("应用没有可读取的窗口，试试右键菜单中的「看屏指导」。") }
        entries = [:]
        owner = app
        window = root
        var queue = [root], lines = [String]()
        let deadline = ProcessInfo.processInfo.systemUptime + 3
        var i = 0
        while i < queue.count && lines.count < 120 && ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            let node = queue[i]
            i += 1
            let role = string(node,"AXRole")
            if string(node,"AXSubrole") == "AXSecureTextField" { continue }
            let title = label(node)
            if !title.isEmpty || ["AXTextField","AXTextArea","AXButton"].contains(role) {
                serial += 1
                entries[serial] = Entry(element:node,label:title,role:role)
                lines.append("\(serial) \(role) \(title)")
            }
            if queue.count < 400, let children = attr(node,"AXChildren") as? [AXUIElement] {
                queue.append(contentsOf:children.prefix(400 - queue.count))
            }
        }
        guard !lines.isEmpty else { throw Issue("未读取到控件，请使用「看屏指导」。") }
        return lines.joined(separator:"\n")
    }
    // Only operate on the exact element from the last foreground snapshot.
    // Address bars need navigation, since AXValue alone does not commit the URL.
    func perform(_ id:Int, value:String?, pid:pid_t, task:String) throws -> URL? {
        guard let app = owner, let before = window, let now = focused(app), CFEqual(before,now),
              let item = entries[id], string(item.element,"AXSubrole") != "AXSecureTextField",
              item.role == string(item.element,"AXRole"), item.label == label(item.element),
              let target = NSWorkspace.shared.frontmostApplication, target.processIdentifier == pid else {
            throw Issue("前台窗口或控件已变化，已取消操作")
        }
        let url = try Self.validate(role:item.role, label:item.label, value:value, bundle:target.bundleIdentifier ?? "", task:task)
        try Task.checkCancellation()
        entries = [:]
        if let url { return url }
        let status: AXError
        if let value { status = AXUIElementSetAttributeValue(item.element,"AXValue" as CFString,value as CFString) }
        else { status = AXUIElementPerformAction(item.element,"AXPress" as CFString) }
        guard status == .success else { throw Issue("应用拒绝控件操作（\(status.rawValue)）") }
        return nil
    }

    static func validate(role:String, label:String, value:String?, bundle:String, task:String = "") throws -> URL? {
        let title = label.folding(options:[.caseInsensitive, .widthInsensitive], locale:nil)
            .filter { !$0.isWhitespace }
        let protectedApps = ["com.apple.systempreferences", "com.apple.SecurityAgent", "com.apple.Passwords",
                             "com.apple.keychainaccess", "com.apple.Terminal", "com.googlecode.iterm2"]
        let sensitive = ["密码","验证码","口令","密钥","授权","允许","删除","清空","移到废纸篓","付款","支付","转账",
                         "下单","购买","发送","发布","提交","汇款","订购","立即支付","password","passcode","securitycode","allow","delete",
                         "erase","movetotrash","checkout","purchase","paynow","placeorder","send","publish","submit"]
        guard !protectedApps.contains(bundle), !sensitive.contains(where:title.contains),
              !["ok","确定","确认","同意","accept","confirm","pay","buy","approve"].contains(title) else {
            throw Issue("已停止，敏感操作需手动完成。")
        }
        if let value {
            guard ["AXTextField","AXTextArea","AXComboBox"].contains(role),
                  !value.isEmpty,
                  value.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil else {
                throw Issue("不支持此输入框或内容过长")
            }
            let address = ["地址和搜索栏","地址栏","智能搜索栏","地址与搜索栏","addressandsearchbar","smartsearchfield"]
            if ["com.google.Chrome","com.apple.Safari"].contains(bundle), address.contains(title) {
                guard let url = WebRoute.destination(value,task:task), WebRoute.mentions(url,in:task) else {
                    throw NavigationIssue.invalid
                }
                return url
            }
            guard value.count <= 120 else { throw Issue("输入内容过长") }
            guard !["javascript:","data:","file:","chrome:","about:"].contains(where: Local.normalize(value).hasPrefix)
                else { throw Issue("无法自动填写此内容") }
        } else {
            guard !title.isEmpty, ["AXButton","AXLink","AXCheckBox","AXRadioButton","AXMenuButton","AXPopUpButton"].contains(role)
                else { throw Issue("此控件不支持直接点击") }
        }
        return nil
    }
}
