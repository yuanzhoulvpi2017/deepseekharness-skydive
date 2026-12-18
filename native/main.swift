import AppKit
import Carbon

final class Panel: NSPanel {
    var options: (() -> NSMenu)?
    var escape: (() -> Void)?
    var switchInput: (() -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown, let menu = options?(), let view = contentView {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
            return
        }
        if event.type == .keyDown, event.keyCode == kVK_ANSI_D,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let switchInput, (firstResponder as? NSTextView)?.hasMarkedText() != true {
            if !event.isARepeat { switchInput() }
            return
        }
        if event.type == .keyDown, event.keyCode == 53, let escape,
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            if !event.isARepeat { escape() }
            return
        }
        super.sendEvent(event)
    }
    override var canBecomeKey: Bool { true }
}

final class CommandField: NSTextField {
    override var placeholderString: String? {
        get { placeholderAttributedString?.string }
        set {
            placeholderAttributedString = newValue.map {
                NSAttributedString(string: $0, attributes: [.foregroundColor: SkydiveStyle.secondary,
                                                           .font: font ?? NSFont.systemFont(ofSize: 17)])
            }
        }
    }
    var beginTyping: () -> Void = {}
    override func mouseDown(with event: NSEvent) {
        beginTyping()
        super.mouseDown(with: event)
    }
}

final class Skydive: NSObject, NSApplicationDelegate {
    let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 60),
                      styleMask: [.borderless, .nonactivatingPanel],
                      backing: .buffered, defer: false)
    let dock = Panel(contentRect: NSRect(x: 0, y: 0, width: 172, height: 48),
                     styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let expand = NSButton()
    let dismiss = NSButton()
    let cancel = NSButton()
    let activity = NSTextField(labelWithString: "")
    let orb = ActivityOrb()
    let dockOrb = ActivityOrb(frame: NSRect(x: 6, y: 12, width: 24, height: 24))
    var lastLevel = 0
    var lastLevelTime: TimeInterval = 0
    var activityTimer: Timer?
    var startedAt = ProcessInfo.processInfo.systemUptime
    var stopping = false
    var pendingEscape: Timer?
    var operation = ""
    var operationTime: TimeInterval = 0
    let pauses = [0.8, 1.4, 2.2]
    var pauseIndex: Int {
        let saved = UserDefaults.standard.integer(forKey: "speechPauseMilliseconds")
        return pauses.firstIndex { Int($0 * 1000) == saved } ?? 1
    }
    var busy: Bool { running || waiting || observer.active || approvalId != nil || questionId != nil }
    let ink = Ink()
    let field = CommandField()
    var approvalId: String?
    let allowApp = NSButton()
    let alwaysApp = NSButton()
    let denyApp = NSButton()
    var choiceButtons: [NSButton] = []
    @objc func chooseReply(_ sender: NSButton) {
        guard let id = questionId, sender.isEnabled, choiceButtons.contains(sender) else { return }
        choiceButtons.forEach { $0.isEnabled = false }
        emit(["action":"choose", "questionId":id, "index":String(sender.tag)])
    }
    var questionId: String?
    let questionLabel = NSTextField(wrappingLabelWithString: "")
    let replyScroll = NSScrollView()
    let replyText = NSTextView(frame: NSRect(x: 0, y: 0, width: 556, height: 100))
    let guidance = Guidance()
    var guideId: String?
    var guideCount = 0
    var continuous = false
    var resumeAfterPrompt = false
    var renewal: Timer?
    var listeningSince: TimeInterval = 0
    var quickFailures = 0
    var silence: Timer?
    var voiceKey: EventHotKeyRef?
    var mode = 0
    var canSwitch: Bool { questionId == nil && approvalId == nil && !running && !waiting && !observer.active }
    var canGuide: Bool { observer.guiding || (canSwitch && !speech.active) }
    var taskAction: String {
        if running { return "steer" }
        switch mode {
        case 1: return "ask"
        case 2: return "observe"
        default: return "execute"
        }
    }
    let speech = Dictation()
    let observer = Watch()
    var hotkey: EventHotKeyRef?
    var stopKey: EventHotKeyRef?
    var running = false
    var waiting = false
    var prefix = ""
    var shortcut = ""
    var settingUpPermission = false

    #if STANDALONE
    lazy var assistant = MacAssistant(self)
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isVisible { dock.orderFrontRegardless() }
        return true
    }
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.appearance = NSAppearance(named: .aqua)
        let root = SkySurface(frame: NSRect(x: 0, y: 0, width: 600, height: 60))
        panel.hasShadow = true
        panel.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Skydive"
        panel.contentView = root
        questionLabel.font = .systemFont(ofSize: 14, weight: .medium)
        questionLabel.textColor = SkydiveStyle.ink
        questionLabel.isHidden = true
        root.addSubview(questionLabel)
        activity.lineBreakMode = .byTruncatingMiddle
        activity.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        activity.textColor = SkydiveStyle.accent
        cancel.title = ""
        cancel.target = self
        cancel.action = #selector(cancelTurn)
        SkydiveStyle.style(cancel, symbol: "xmark", hint: "停止当前任务")
        for view in [orb, activity, cancel] {
            view.isHidden = true
            root.addSubview(view)
        }
        for button in [denyApp, allowApp, alwaysApp] {
            let allow = button === allowApp
            button.title = allow ? "仅本会话允许" : button === alwaysApp ? "始终允许" : "拒绝"
            button.target = self
            button.action = #selector(decideApp(_:))
            button.frame = NSRect(x: allow ? 440 : button === alwaysApp ? 310 : 210,
                                  y: 13, width: allow ? 140 : button === alwaysApp ? 120 : 90, height: 34)
            button.isBordered = false
            button.wantsLayer = true
            button.layer?.cornerRadius = 12
            button.layer?.backgroundColor = allow ? SkydiveStyle.accent.cgColor : SkydiveStyle.control.cgColor
            button.contentTintColor = allow ? .white : SkydiveStyle.ink
            button.isHidden = true
            root.addSubview(button)
        }
        replyScroll.drawsBackground = false
        replyScroll.hasVerticalScroller = true
        replyScroll.autohidesScrollers = true
        replyScroll.frame = NSRect(x: 16, y: 63, width: 568, height: 100)
        replyText.drawsBackground = false
        replyText.isEditable = false
        replyText.isSelectable = true
        replyText.isVerticallyResizable = true
        replyText.autoresizingMask = [.width]
        replyText.textContainer?.widthTracksTextView = true
        replyText.font = .systemFont(ofSize: 14)
        replyText.textColor = SkydiveStyle.ink
        replyScroll.documentView = replyText
        replyScroll.isHidden = true
        root.addSubview(replyScroll)
        field.frame = NSRect(x: 20, y: 15, width: 560, height: 28)
        field.setAccessibilityLabel("Skydive 指令")
        panel.options = { [unowned self] in self.optionsMenu() }
        panel.escape = { [unowned self] in self.handleEscape() }
        panel.switchInput = { [unowned self] in
            if self.speech.active || self.continuous { self.endVoice() }
            else { self.toggleLive() }
        }
        field.isBezeled = false
        field.drawsBackground = false
        field.controlSize = .large
        field.backgroundColor = SkydiveStyle.frost
        field.textColor = SkydiveStyle.ink
        field.font = .systemFont(ofSize: 17)
        field.placeholderString = "说出任务，或点这里打字…"
        field.beginTyping = { [weak self] in
            if self?.speech.active == true || self?.continuous == true { self?.endVoice() }
        }
        field.target = self
        field.action = #selector(submit)
        field.focusRingType = .none
        root.addSubview(field)
        speech.level = { [weak self] in self?.showLevel($0) }
        speech.started = {
            self.listeningSince = ProcessInfo.processInfo.systemUptime
            self.refresh(self.continuous ? "正在听 · 停顿后自动发送" : "本机听写 · 结束后请核对文字")
            self.emit(["action": "listening"])
        }
        speech.update = { self.transcript($0) }
        speech.finalized = { if self.continuous { self.finishPhrase() } }
        speech.ended = { [weak self] message, renewable in
            guard let self else { return }
            self.showLevel(0)
            self.silence?.invalidate()
            if self.continuous && !self.waiting {
                if renewable && self.canListen {
                    let brief = ProcessInfo.processInfo.systemUptime - self.listeningSince < 2
                    self.quickFailures = brief ? self.quickFailures + 1 : 0
                    if self.quickFailures <= 3 {
                        self.refresh("正在恢复语音…")
                        self.renewal = Timer.scheduledTimer(withTimeInterval: brief ? 0.35 * Double(self.quickFailures) : 0.08,
                                                           repeats: false) { [weak self] _ in
                            self?.listen()
                        }
                        return
                    }
                }
                self.continuous = false
            }
            self.refresh(message)
            #if STANDALONE
            if !renewable && !self.waiting && !message.hasPrefix("已结束听写") && !self.running {
                self.receive(["reply":message,"ok":true])
            }
            #endif
            if self.field.isEditable { self.panel.makeFirstResponder(self.field) }
        }
        observer.screenChanged = { self.guidance.clearRing() }
        observer.frame = { data in self.requestGuide(data) }
        observer.ended = { message in
            if self.guideId != nil { self.emit(["action": "cancelGuide"]) }
            self.guideId = nil
            self.guidance.hide()
            self.refresh(message)
        }
        observer.status = { message in self.refresh(message) }
        observer.changed = { self.post("observe") }
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x534b5944 else { return OSStatus(eventNotHandledErr) }
            if id.id == 1 { skydive.toggle() }
            if id.id == 2 { skydive.interrupt() }
            if id.id == 3 { skydive.voiceShortcut() }
            return noErr
        }, 1, &event, nil, nil)
        #if STANDALONE
        let modifiers = UInt32(controlKey | optionKey | shiftKey)
        let keys = "⌃⌥⇧"
        #else
        let modifiers = UInt32(controlKey | optionKey)
        let keys = "⌃⌥"
        #endif
        let code = RegisterEventHotKey(UInt32(kVK_ANSI_P), modifiers,
                                      EventHotKeyID(signature: 0x534b5944, id: 1),
                                      GetApplicationEventTarget(), 0, &hotkey)
        shortcut = code == noErr ? keys + "P 显示或隐藏" : "快捷键被占用"
        let stopCode = RegisterEventHotKey(UInt32(kVK_ANSI_Period), modifiers,
                                         EventHotKeyID(signature: 0x534b5944, id: 2),
                                         GetApplicationEventTarget(), 0, &stopKey)
        if stopCode == noErr { shortcut += "  ·  " + keys + ". 停止" }
        let voiceCode = RegisterEventHotKey(UInt32(kVK_ANSI_V), modifiers,
                                          EventHotKeyID(signature: 0x534b5944, id: 3),
                                          GetApplicationEventTarget(), 0, &voiceKey)
        if voiceCode == noErr { shortcut += "  ·  " + keys + "V 连续语音" }
        dock.title = panel.title
        dock.level = .floating
        dock.isOpaque = false
        dock.backgroundColor = .clear
        dock.hasShadow = true
        dock.hidesOnDeactivate = false
        dock.isMovableByWindowBackground = true
        dock.collectionBehavior = panel.collectionBehavior
        dock.appearance = panel.appearance
        let surface = SkySurface(frame: dock.frame)
        dock.contentView = surface
        expand.title = "  开始对话"
        expand.target = self
        expand.action = #selector(show)
        SkydiveStyle.style(expand, image: SkydiveStyle.orb, hint: "开始对话，展开并开始语音")
        expand.font = .systemFont(ofSize: 14, weight: .semibold)
        expand.contentTintColor = SkydiveStyle.accent
        expand.layer?.backgroundColor = NSColor.clear.cgColor
        expand.frame = NSRect(x: 8, y: 5, width: 114, height: 38)
        surface.addSubview(expand)
        surface.addSubview(dockOrb)
        dismiss.title = ""
        dismiss.target = self
        dismiss.action = #selector(dismissDock)
        SkydiveStyle.style(dismiss, symbol: "xmark", hint: "关闭浮条")
        dismiss.frame = NSRect(x: 132, y: 9, width: 30, height: 30)
        surface.addSubview(dismiss)
        if let screen = NSScreen.main?.visibleFrame {
            dock.setFrameOrigin(NSPoint(x: screen.midX - dock.frame.width / 2, y: screen.maxY - dock.frame.height - 12))
        }
        refresh("点开始对话开启语音")
        dock.orderFrontRegardless()
        emit(["action": "ready", "shortcut": shortcut])
        #if STANDALONE
        assistant.start()
        #else
        DispatchQueue.global().async {
            while let line = readLine() {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                DispatchQueue.main.async { self.receive(obj) }
            }
            DispatchQueue.main.async { self.quit() }
        }
        #endif
    }

    @objc func collapse() {
        if panel.isVisible {
            let edge = panel.frame
            dock.setFrameOrigin(NSPoint(x: edge.midX - dock.frame.width/2, y: edge.maxY - dock.frame.height))
            toggle()
        }
        dock.orderFrontRegardless()
        refreshActivity()
    }

    @objc func show() { presentPanel(listenOnOpen:true) }

    func presentPanel(listenOnOpen:Bool) {
        if dock.isVisible {
            let screen = dock.screen?.visibleFrame ?? dock.frame
            let x = max(screen.minX, min(screen.maxX - 600, dock.frame.midX - 300))
            panel.setFrameOrigin(NSPoint(x: x, y: max(screen.minY, min(screen.maxY, dock.frame.maxY) - panel.frame.height)))
            dock.orderOut(nil)
        }
        emit(["action": "expanded"])
        panel.makeKeyAndOrderFront(nil)
        refreshActivity()
        if listenOnOpen && !settingUpPermission && questionId == nil && approvalId == nil && text.isEmpty && !waiting && !observer.active && !speech.active {
            continuous = true
            listen()
        } else if field.isEditable {
            panel.makeFirstResponder(field)
        }
    }

    func voiceShortcut() {
        if panel.isVisible { toggleLive() }
        else { show() }
    }

    @objc func drawOnScreen() {
        if ink.active { ink.hide() }
        else { ink.show(near: panel) }
    }

    func handleEscape() {
        guard busy else { return collapse() }
        if pendingEscape != nil {
            pendingEscape?.invalidate()
            pendingEscape = nil
            interrupt()
            return
        }
        pendingEscape = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            self?.pendingEscape = nil
            self?.collapse()
        }
        updateActivity()
    }

    func toggle() {
        pendingEscape?.invalidate()
        pendingEscape = nil
        if panel.isVisible {
            endVoice()
            observer.stop()
            ink.hide()
            panel.orderOut(nil)
            refreshActivity()
            emit(["action": "compact"])
        } else { show() }
    }

    func emit(_ data: [String: String]) {
        #if STANDALONE
        assistant.handle(data)
        #else
        if var line = try? JSONSerialization.data(withJSONObject: data) {
            line.append(10)
            FileHandle.standardOutput.write(line)
        }
        #endif
    }

    func optionsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        @discardableResult func add(_ title: String, _ action: Selector, _ enabled: Bool = true) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            return item
        }
        for (index, title) in ["自动", "只问答", "指路"].enumerated() {
            let item = add(title, #selector(selectMode(_:)), canSwitch)
            item.tag = index
            item.state = mode == index ? .on : .off
        }
        #if STANDALONE
        menu.addItem(assistant.permissionItem(.control))
        menu.addItem(assistant.permissionItem(.screen))
        menu.addItem(assistant.settingsItem())
        let remote = add("通过 Ubuntu MiniCPM 转录语音", #selector(toggleMini), canSwitch)
        remote.state = speech.useMini ? .on : .off
        #endif
        add("新会话", #selector(newSession), canSwitch)
        let pace = NSMenu()
        for (index, title) in ["快速 · 0.8 秒", "标准 · 1.4 秒", "从容 · 2.2 秒"].enumerated() {
            let item = pace.addItem(withTitle: title, action: #selector(selectPause(_:)), keyEquivalent: "")
            item.tag = index
            item.target = self
            item.state = pauseIndex == index ? .on : .off
        }
        let entry = menu.addItem(withTitle:"语音停顿时长", action:nil, keyEquivalent:"")
        entry.submenu = pace
        menu.addItem(.separator())
        if !settingUpPermission {
            add(continuous || resumeAfterPrompt ? "关闭语音" : "连续语音", #selector(toggleLive), continuous || resumeAfterPrompt || (!speech.active && !waiting && questionId == nil && approvalId == nil && !observer.active))
            add(speech.active ? "结束听写" : "听写", #selector(dictate), !continuous && !waiting && !observer.active && approvalId == nil)
        }
        add(observer.guiding ? "结束指导" : "看屏指导", #selector(showGuide), canGuide)
        add(observer.active ? "取消观察" : "变化后复查", #selector(observe), !observer.guiding && (observer.active || (canSwitch && !speech.active)))
        add("标注", #selector(drawOnScreen))
        add("停止本轮", #selector(cancelTurn), running || waiting || speech.active || observer.active)
        menu.addItem(.separator())
        add("收起", #selector(collapse))
        add("关闭", #selector(quit))
        return menu
    }

    #if STANDALONE
    @objc func toggleMini() {
        endVoice()
        speech.useMini.toggle()
        speech.pause = pauses[pauseIndex]
        refresh(speech.useMini ? "下一次语音将通过 SSH 发送至 Ubuntu 转录" : "已切换到本机听写")
    }
    #endif
    @objc func selectPause(_ item: NSMenuItem) {
        UserDefaults.standard.set(Int(pauses[item.tag] * 1000), forKey:"speechPauseMilliseconds")
    }

    @objc func selectMode(_ item: NSMenuItem) {
        guard canSwitch else { return }
        mode = item.tag
        modeChanged()
    }

    @objc func dismissDock() {
        if busy { cancelTurn() } else { quit() }
    }

    func updateActivity() {
        let elapsed = Int(ProcessInfo.processInfo.systemUptime - startedAt)
        let phase: String
        if stopping { phase = "正在停止" }
        else if settingUpPermission { phase = "等待系统授权" }
        else if approvalId != nil { phase = "等待授权" }
        else if questionId != nil { phase = "等待回复" }
        else if waiting { phase = "正在提交" }
        else if observer.active { phase = observer.guiding ? "看屏指导" : "正在观察" }
        else { phase = "运行中" }
        let clock = String(format: "%02d:%02d", elapsed / 60, elapsed % 60)
        let recent = ProcessInfo.processInfo.systemUptime - operationTime < 3
        let detail = pendingEscape != nil ? "再按一次 Esc 停止" :
            (phase == "运行中" && recent && !operation.isEmpty ? operation : phase)
        activity.stringValue = clock + "  ·  " + detail
        expand.title = busy ? " " + phase + " " + clock : "  开始对话"
    }

    func showLevel(_ value: CGFloat) {
        orb.sample(value)
        // Only send a coarse meter value to the owner UI, at most ten times per second.
        let now = ProcessInfo.processInfo.systemUptime
        let level = busy ? 0 : Int((value * 8).rounded())
        guard level != lastLevel, level == 0 || now - lastLevelTime >= 0.1 else { return }
        lastLevelTime = now
        lastLevel = level
        emit(["action":"meter", "level":String(level)])
    }

    func refreshActivity() {
        if busy && activityTimer == nil {
            startedAt = ProcessInfo.processInfo.systemUptime
            activityTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.updateActivity()
            }
        } else if !busy {
            stopping = false
            activityTimer?.invalidate()
            activityTimer = nil
        }
        activity.isHidden = !busy
        let listening = !busy && speech.active
        if !listening { showLevel(0) }
        orb.display(!panel.isVisible ? .hidden : busy ? .running : listening ? .listening : .hidden)
        dockOrb.display(dock.isVisible && busy ? .running : .hidden)
        field.frame = NSRect(x: listening ? 59 : 20, y: 15, width: listening ? 521 : 560, height: 28)
        if listening { orb.frame = NSRect(x: 13, y: 12, width: 36, height: 36) }
        expand.frame = NSRect(x: busy ? 30 : 8, y: 5, width: busy ? 101 : 114, height: 38)
        cancel.isHidden = !busy
        cancel.isEnabled = !stopping
        dismiss.isEnabled = !stopping
        dismiss.toolTip = busy ? "停止当前任务" : "关闭浮条"
        dismiss.setAccessibilityLabel(dismiss.toolTip)
        expand.imagePosition = busy ? .noImage : .imageLeading
        expand.font = .monospacedDigitSystemFont(ofSize: busy ? 12 : 14, weight: .semibold)
        expand.toolTip = busy ? "展开查看任务" : "开始对话，展开并开始语音"
        expand.setAccessibilityLabel(expand.toolTip)
        updateActivity()
        layoutReply()
    }

    func refresh(_ message: String) {
        refreshActivity()
        field.isEditable = !settingUpPermission && !waiting && !speech.active && !observer.active && approvalId == nil
        field.toolTip = message + " · 右键更多选项 · Esc 收起"
        if approvalId != nil { field.placeholderString = "等待 DSH 确认…" }
        else if questionId != nil { field.placeholderString = "输入回答，按回车回复…" }
        else if waiting || observer.active { field.placeholderString = message }
        else if continuous && !speech.active { field.placeholderString = "正在恢复语音…" }
        else if speech.active { field.placeholderString = running ? "正在听，补充指令…" : replyText.string.isEmpty ? "正在听，说出任务或点这里打字…" : "正在听，继续说下一件事…" }
        else if running { field.placeholderString = "正在执行，输入补充指令…" }
        else if message.contains("失败") || message.contains("请") || message.contains("不可用") { field.placeholderString = message }
        else { field.placeholderString = ["输入任务，按回车发送…", "只问答 · 输入问题…", "指路 · 输入目标窗口和问题…"][mode] }
    }

    func layoutReply() {
        let notice = questionId != nil || approvalId != nil
        let visible = !notice && !replyText.string.isEmpty
        replyScroll.isHidden = !visible
        var height: CGFloat = notice ? 126 : 60
        if !choiceButtons.isEmpty { height = questionLabel.frame.maxY + 4 }
        if !allowApp.isHidden { height = 116 }
        if visible {
            replyScroll.frame.origin.y = settingUpPermission ? 90 : 63
            let measured = replyText.attributedString().boundingRect(
                with: NSSize(width: 540, height: 130), options: [.usesLineFragmentOrigin, .usesFontLeading])
            let lines = min(116, max(28, ceil(measured.height) + 8))
            replyScroll.frame.size.height = lines
            height = replyScroll.frame.minY + 13 + lines
        }
        if busy {
            height += 38
            orb.frame = NSRect(x: 16, y: height - 37, width: 26, height: 26)
            activity.frame = NSRect(x: 50, y: height - 34, width: 480, height: 20)
            cancel.frame = NSRect(x: 556, y: height - 39, width: 30, height: 30)
        }
        var frame = panel.frame
        guard frame.height != height else { return }
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        if let screen = panel.screen { frame.origin.y = max(screen.visibleFrame.minY, min(frame.minY, screen.visibleFrame.maxY - height)) }
        panel.setFrame(frame, display: true)
    }

    @objc func decideApp(_ button: NSButton) {
        guard let id = approvalId, !button.isHidden, button.isEnabled else { return }
        guard !stopping else { return }
        for option in [denyApp, allowApp, alwaysApp] { option.isEnabled = false }
        let choice = button === allowApp ? "session" : button === alwaysApp ? "always" : "deny"
        emit(["action":"appDecision", "approvalId":id, "choice":choice])
    }

    func receive(_ data: [String: Any]) {
        if running, let action = data["operation"] as? String {
            operation = action
            operationTime = ProcessInfo.processInfo.systemUptime
            updateActivity()
            return
        }
        if let reply = data["reply"] as? String {
            if replyText.string != reply {
                let follow = replyText.string.isEmpty || replyScroll.contentView.bounds.maxY >= replyText.bounds.height - 10
                replyText.string = reply
                layoutReply()
                if follow { replyText.scrollToEndOfDocument(nil) }
            }
        }
        #if !STANDALONE
        if let id = data["approvalId"] as? String {
            pauseForPrompt()
            approvalId = id
            questionLabel.frame = NSRect(x: 20, y: 59, width: 560, height: 60)
            let systemInput = data["systemInput"] as? Bool == true
            if systemInput || data["appName"] is String {
                let name = data["appName"] as? String ?? ""
                questionLabel.frame = NSRect(x: 20, y: 57, width: 560, height: 44)
                questionLabel.stringValue = systemInput
                    ? "允许 Skydive 直接控制键盘和鼠标吗？可能打断你的操作。\n仅本次会话有效，关闭会话或重启 DSH 后失效。"
                    : "允许 Skydive 启动、读取、截屏并控制「" + name + "」吗？"
                field.isHidden = true
                let remember = !systemInput && data["canRemember"] as? Bool == true
                denyApp.frame.origin.x = remember ? 210 : 340
                alwaysApp.toolTip = "在当前 DSH 配置中保存，后续会话也可操作此应用"
                for button in [denyApp, allowApp, alwaysApp] {
                    button.isEnabled = true
                    button.isHidden = button === alwaysApp && !remember
                }
            } else {
                questionLabel.stringValue = "请前往 DSH「Skydive · 桌面助手」会话查看并处理授权请求。"
            }
            questionLabel.isHidden = false
            layoutReply()
            refresh("")
            return
        }
        if let id = data["dismissApproval"] as? String, id == approvalId {
            approvalId = nil
            alwaysApp.isHidden = true
            allowApp.isHidden = true
            denyApp.isHidden = true
            field.isHidden = false
            questionLabel.isHidden = true
            layoutReply()
            refresh("")
            resumeVoiceIfNeeded()
            return
        }
        if let id = data["questionId"] as? String, let question = data["question"] as? String, panel.isVisible {
            pauseForPrompt()
            questionId = id
            questionLabel.stringValue = question
            let choices = data["choices"] as? [[String:String]] ?? []
            for (index, choice) in choices.enumerated() {
                let button = NSButton(title: choice["label"] ?? "", target: self, action: #selector(chooseReply(_:)))
                button.tag = index
                button.toolTip = choice["description"]
                button.frame = NSRect(x: 20, y: 12 + (choices.count - index - 1) * 39, width: 560, height: 34)
                button.isBordered = false
                button.wantsLayer = true
                button.layer?.cornerRadius = 12
                button.layer?.backgroundColor = SkydiveStyle.control.cgColor
                button.contentTintColor = SkydiveStyle.ink
                panel.contentView?.addSubview(button)
                choiceButtons.append(button)
            }
            field.isHidden = !choices.isEmpty
            let bottom = choices.isEmpty ? 59 : 16 + 39 * choices.count
            questionLabel.frame = NSRect(x: 20, y: bottom, width: 560, height: 64)
            questionLabel.isHidden = false
            layoutReply()
            field.placeholderString = "输入回答，或点听写后核对…"
            refresh("")
            return
        }
        if let id = data["dismissQuestion"] as? String, id == questionId {
            speech.stop()
            questionId = nil
            choiceButtons.forEach { $0.removeFromSuperview() }
            choiceButtons.removeAll()
            field.isHidden = false
            questionLabel.isHidden = true
            questionLabel.stringValue = ""
            layoutReply()
            field.placeholderString = "说出任务，或点这里打字…"
            if data["answered"] as? Bool == true {
                field.stringValue = ""
                refresh("已回复 · 继续执行")
            } else { refresh("问题已关闭") }
            resumeVoiceIfNeeded()
            return
        }
        #endif
        if data["expand"] as? Bool == true && !panel.isVisible { show() }
        if let id = data["guideId"] as? String {
            guard id == guideId, observer.guiding else { return }
            guideId = nil
            observer.awaitingAnswer = false
            if data["failed"] as? Bool == true {
                return observer.stop(data["hint"] as? String ?? "指导失败")
            }
            guidance.answer(data, windowID:observer.targetID, windowSize:observer.targetSize)
            refresh("看屏指导 · 已分析第 "+String(guideCount)+" 张 · 画面变化时更新")
            return
        }
        if let state = data["running"] as? Bool, running != state {
            operation = ""
            running = state
            refreshActivity()
            if running { observer.stop() }
            if continuous && speech.active {
                refresh(running ? "正在听取调整指令 · 停顿后自动发送" : "正在听 · 停顿后自动发送")
            } else if !speech.active { refresh(running ? "正在执行" : "可继续提问或开始新任务") }
        }
        if let ok = data["ok"] as? Bool {
            waiting = false
            if ok && data["clear"] as? Bool == true { field.stringValue = "" }
            if !ok { continuous = false; stopping = false }
            if continuous && canListen { listen() }
            else { refresh(data["message"] as? String ?? shortcut) }
        }
    }

    @objc func quit() {
        endVoice()
        observer.stop()
        ink.hide()
        NSApp.terminate(nil)
    }

    @objc func dictate() {
        guard !settingUpPermission else { return }
        if speech.active { return speech.stop() }
        prefix = field.stringValue
        speech.start()
        refresh("正在准备麦克风和语音识别…")
    }

    var canListen: Bool {
        !settingUpPermission && panel.isVisible && questionId == nil && approvalId == nil && !waiting &&
            !stopping && !observer.active && !speech.active && text.isEmpty
    }

    func pauseForPrompt() {
        let resume = continuous
        endVoice()
        resumeAfterPrompt = resume
    }

    func resumeVoiceIfNeeded() {
        defer { resumeAfterPrompt = false }
        guard resumeAfterPrompt, canListen else { return }
        continuous = true
        listen()
    }

    func listen() {
        renewal?.invalidate()
        renewal = nil
        guard continuous, canListen else { return }
        prefix = ""
        #if STANDALONE
        speech.pause = pauses[pauseIndex]
        #endif
        speech.start()
        refresh("正在准备麦克风和语音识别…")
    }

    func endVoice() {
        resumeAfterPrompt = false
        renewal?.invalidate()
        renewal = nil
        quickFailures = 0
        continuous = false
        silence?.invalidate()
        speech.stop()
        refresh("已关闭语音 · 可直接打字")
        if field.isEditable { panel.makeFirstResponder(field) }
    }

    @objc func toggleLive() {
        guard !settingUpPermission else { return }
        if continuous || resumeAfterPrompt { return endVoice() }
        guard questionId == nil && approvalId == nil && !waiting && !observer.active && !speech.active else { return }
        guard text.isEmpty else { return refresh("输入框中有草稿，请先发送或清空") }
        continuous = true
        listen()
    }

    func transcript(_ words: String) {
        field.stringValue = prefix + words
        if let editor = field.currentEditor(), !editor.isEditable {
            editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
        }
        guard continuous else { return }
        silence?.invalidate()
        let command = words.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        if ["停止", "停一下", "停止执行", "取消任务", "我来操作", "我来接管", "停手"].contains(command) {
            field.stringValue = ""
            interrupt()
            return
        }
        if ["结束听写", "关闭语音", "结束语音"].contains(command) {
            field.stringValue = ""
            endVoice()
            return
        }
        if !command.isEmpty {
            silence = Timer.scheduledTimer(withTimeInterval: pauses[pauseIndex], repeats: false) { _ in self.finishPhrase() }
        }
    }

    func finishPhrase() {
        guard continuous, !waiting, !text.isEmpty else { return }
        let command = text.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        let switches = ["自动模式": 0, "问答模式": 1, "指路模式": 2]
        if command == "新会话" || switches[command] != nil {
            field.stringValue = ""
            guard canSwitch else {
                endVoice()
                return refresh("请先结束当前任务")
            }
            if let index = switches[command] {
                endVoice()
                mode = index
                modeChanged()
                continuous = true
                DispatchQueue.main.async {
                    if self.continuous && self.panel.isVisible { self.listen() }
                }
            } else { newSession() }
            return
        }
        if ink.respond(to: command, near: panel) {
            endVoice()
            field.stringValue = ""
            continuous = true
            DispatchQueue.main.async {
                if self.continuous && self.panel.isVisible { self.listen() }
            }
            return
        }
        if command.hasPrefix("看屏指导") {
            endVoice()
            field.stringValue = String(command.dropFirst(4)).trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
            if canGuide { showGuide() }
            else { refresh("请等待本轮结束后再开始指导") }
            return
        }
        guard text.count <= 4000 else { endVoice(); return refresh("指令过长，请编辑后再发送") }
        waiting = true
        speech.stop()
        post(taskAction)
    }

    @objc func showGuide() {
        ink.hide()
        if observer.guiding { return observer.stop() }
        guard !text.isEmpty else { return refresh("先输入或听写问题，例如：在哪里调整字号？") }
        guard text.count <= 4000 else { return refresh("问题最多 4000 字") }
        guard canGuide else { return }
        #if !STANDALONE
        let alert = NSAlert()
        alert.messageText = "选择窗口后开始看屏指导"
        alert.informativeText = "提示圈会短暂显示在所选窗口上，不会点击。所选窗口的截图会存入 DSH 附件并发送给 DeepSeek 账号的 Flash 模型。最多 2 分钟、12 张。"
        alert.addButton(withTitle: "选择窗口")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn, canGuide else { return }
        #endif
        guideCount = 0
        observer.pick(guide: true)
        #if STANDALONE
        refresh("选择窗口后发往 Ubuntu · 最多 2 分钟、12 张")
        #else
        refresh("请选择要指导的窗口")
        #endif
    }

    func requestGuide(_ data: Data) {
        guard guideCount < 12, let image = NSImage(data: data) else { return observer.stop("本次指导已结束") }
        let id = UUID().uuidString
        guideId = id
        guideCount += 1
        guidance.show(image, near: panel)
        emit(["action":"guide", "guideId":id, "text":text, "image":data.base64EncodedString()])
    }

    @objc func modeChanged() {
        refresh(["自动判断是否需要操作电脑", "只用对话回答 · 工具调用已停用", "请说明目标窗口和问题 · 提示模型只读观察"][mode])
    }

    @objc func newSession() {
        guard canSwitch else { return }
        waiting = true
        silence?.invalidate()
        speech.stop()
        if !text.isEmpty { continuous = false }
        refresh("正在切换会话…")
        emit(["action": "newSession"])
    }

    @objc func observe() {
        if observer.active { return observer.stop() }
        guard !text.isEmpty, text.count <= 4000 else { return refresh("请先填写目标应用和复查问题，例如 Safari 下载完成了吗？") }
        ink.hide()
        observer.pick()
        refresh("请选择目标窗口，变化后自动发送此问题")
    }

    var text: String { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    @objc func submit() {
        guard field.isEditable else { return }
        if let id = questionId {
            guard choiceButtons.isEmpty else { return }
            guard !text.isEmpty, text.count <= 4000 else { return }
            field.isEditable = false
            emit(["action":"answer", "questionId":id, "text":text])
            return
        }
        #if STANDALONE
        if !running && !waiting && text.hasPrefix("看屏指导") {
            endVoice()
            field.stringValue = String(text.dropFirst(4)).trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
            showGuide()
            return
        }
        #endif
        post(taskAction)
    }

    func interrupt() {
        ink.hide()
        if running || waiting { cancelTurn() }
        else {
            observer.stop()
            endVoice()
        }
    }

    @objc func cancelTurn() {
        pendingEscape?.invalidate()
        pendingEscape = nil
        guard !stopping else { return }
        stopping = running || waiting
        endVoice()
        if !running && !waiting { return observer.stop() }
        observer.stop()
        emit(["action": "stop"])
        refresh("正在请求停止…")
    }

    func post(_ action: String) {
        ink.hide()
        guard !text.isEmpty, text.count <= 4000 else { return refresh("请输入 1 到 4000 字的指令") }
        waiting = true
        refresh("正在提交…")
        emit(["action": action, "text": text])
    }
}

#if !STANDALONE
connectToSkydiveHost()
#endif
let app = NSApplication.shared
let skydive = Skydive()
app.setActivationPolicy(.accessory)
app.delegate = skydive
app.run()
