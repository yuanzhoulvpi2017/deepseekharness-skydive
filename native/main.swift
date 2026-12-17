import AppKit
import Carbon

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class CommandField: NSTextField {
    var beginTyping: () -> Void = {}
    override func mouseDown(with event: NSEvent) {
        beginTyping()
        super.mouseDown(with: event)
    }
}

final class Skydive: NSObject, NSApplicationDelegate {
    let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 186),
                      styleMask: [.borderless, .nonactivatingPanel],
                      backing: .buffered, defer: false)
    let dock = Panel(contentRect: NSRect(x: 0, y: 0, width: 202, height: 48),
                     styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let expand = NSButton()
    let ink = Ink()
    let meter = VoiceMeter(frame: NSRect(x: 443, y: 144, width: 66, height: 24))
    let field = CommandField()
    let label = NSTextField(labelWithString: "")
    var questionId: String?
    let questionLabel = NSTextField(wrappingLabelWithString: "")
    let replyScroll = NSScrollView()
    let replyText = NSTextView(frame: NSRect(x: 0, y: 0, width: 556, height: 100))
    let replyTitle = NSTextField(labelWithString: "")
    let mic = NSButton()
    let live = NSButton()
    let guide = NSButton()
    let guidance = Guidance()
    var guideId: String?
    var guideCount = 0
    var continuous = false
    var silence: Timer?
    var voiceKey: EventHotKeyRef?
    let modes = NSSegmentedControl(labels: ["自动", "只问答", "指路"], trackingMode: .selectOne, target: nil, action: nil)
    let fresh = NSButton()
    var taskAction: String {
        if running { return "steer" }
        switch modes.selectedSegment {
        case 1: return "ask"
        case 2: return "observe"
        default: return "execute"
        }
    }
    let send = NSButton()
    let watch = NSButton()
    let stop = NSButton()
    let speech = Dictation()
    let observer = Watch()
    var hotkey: EventHotKeyRef?
    var stopKey: EventHotKeyRef?
    var running = false
    var waiting = false
    var prefix = ""
    var shortcut = ""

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
        panel.appearance = NSAppearance(named: .darkAqua)
        let root = SkySurface(frame: NSRect(x: 0, y: 0, width: 600, height: 186))
        panel.hasShadow = true
        panel.title = "dsh-skydive"
        panel.contentView = root
        questionLabel.font = .systemFont(ofSize: 14, weight: .medium)
        questionLabel.textColor = SkydiveStyle.mint
        questionLabel.isHidden = true
        root.addSubview(questionLabel)
        replyScroll.drawsBackground = false
        replyScroll.hasVerticalScroller = true
        replyScroll.autohidesScrollers = true
        replyScroll.frame = NSRect(x: 16, y: 183, width: 568, height: 100)
        replyText.drawsBackground = false
        replyText.isEditable = false
        replyText.isSelectable = true
        replyText.isVerticallyResizable = true
        replyText.autoresizingMask = [.width]
        replyText.textContainer?.widthTracksTextView = true
        replyText.font = .systemFont(ofSize: 14)
        replyText.textColor = .white
        replyScroll.documentView = replyText
        replyTitle.frame = NSRect(x: 19, y: 288, width: 550, height: 20)
        replyTitle.font = .systemFont(ofSize: 12, weight: .semibold)
        replyTitle.textColor = SkydiveStyle.mint
        replyTitle.isHidden = true
        replyScroll.isHidden = true
        root.addSubview(replyTitle)
        root.addSubview(replyScroll)
        let logo = NSImageView(frame: NSRect(x: 16, y: 139, width: 34, height: 34))
        logo.image = NSImage(named: "dsh-skydive")
        logo.wantsLayer = true
        logo.layer?.cornerRadius = 9
        logo.layer?.masksToBounds = true
        let title = NSTextField(labelWithString: "dsh-skydive")
        title.font = .systemFont(ofSize: 15, weight: .bold)
        title.frame = NSRect(x: 58, y: 145, width: 98, height: 22)
        label.frame = NSRect(x: 162, y: 146, width: 274, height: 19)
        label.font = .systemFont(ofSize: 12)
        label.textColor = SkydiveStyle.secondary
        label.lineBreakMode = .byTruncatingTail
        field.frame = NSRect(x: 29, y: 93, width: 542, height: 28)
        let entry = NSView(frame: NSRect(x: 16, y: 84, width: 568, height: 48))
        entry.wantsLayer = true
        entry.layer?.cornerRadius = 16
        entry.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.075).cgColor
        root.addSubview(entry)
        field.isBezeled = false
        field.drawsBackground = false
        field.controlSize = .large
        field.backgroundColor = NSColor(srgbRed: 0.09, green: 0.18, blue: 0.18, alpha: 1)
        field.font = .systemFont(ofSize: 17)
        field.placeholderString = "说出任务，或点这里打字…"
        field.beginTyping = { [weak self] in
            if self?.speech.active == true { self?.endVoice() }
        }
        field.target = self
        field.action = #selector(submit)
        field.focusRingType = .none
        let note = NSTextField(labelWithString: "⌃⌥V  语音      ⌃⌥.  停止      ↵  发送")
        note.font = .systemFont(ofSize: 11)
        note.textColor = SkydiveStyle.secondary
        note.frame = NSRect(x: 359, y: 10, width: 225, height: 18)
        for view in [logo, title, label, meter, field, note] { root.addSubview(view) }
        func control(_ button: NSButton, _ text: String, _ symbol: String, _ hint: String,
                     _ action: Selector, _ x: Int, _ width: Int) {
            button.title = text
            button.frame = NSRect(x: x, y: 41, width: width, height: 34)
            button.target = self
            button.action = action
            SkydiveStyle.style(button, symbol: symbol, hint: hint)
            root.addSubview(button)
        }
        control(mic, "听写", "mic", "听写后手动确认", #selector(dictate), 16, 80)
        control(live, "连续语音", "waveform", "连续语音 · 停顿后发送", #selector(toggleLive), 102, 112)
        control(guide, "看屏指导", "viewfinder", "选择窗口并查看指引", #selector(showGuide), 220, 100)
        control(watch, "", "eye", "画面变化后复查一次", #selector(observe), 326, 38)
        control(NSButton(), "标注", "pencil.tip", "在桌面画线和标注", #selector(drawOnScreen), 370, 72)
        control(stop, "", "stop.fill", "停止本轮", #selector(cancelTurn), 448, 38)
        control(send, "执行", "arrow.up", "提交当前任务", #selector(submit), 492, 92)
        modes.selectedSegment = 0
        modes.target = self
        modes.action = #selector(modeChanged)
        modes.frame = NSRect(x: 16, y: 6, width: 208, height: 28)
        modes.toolTip = "自动执行、只用对话回答，或通过 DSH 观察窗口并指路"
        root.addSubview(modes)
        control(fresh, "新会话", "plus", "下次发送时开始独立会话，保留草稿和 DSH 历史", #selector(newSession), 232, 96)
        fresh.frame = NSRect(x: 232, y: 7, width: 96, height: 26)
        let fold = NSButton()
        control(fold, "", "minus", "收起并停止听取", #selector(collapse), 518, 30)
        fold.frame = NSRect(x: 518, y: 141, width: 30, height: 30)
        let close = NSButton()
        control(close, "", "xmark", "关闭悬浮窗", #selector(quit), 554, 30)
        close.frame = NSRect(x: 554, y: 141, width: 30, height: 30)
        send.layer?.backgroundColor = SkydiveStyle.mint.cgColor
        send.contentTintColor = SkydiveStyle.background
        stop.contentTintColor = .systemPink
        speech.started = {
            self.refresh(self.continuous ? "正在听 · 停顿后自动发送" : "本机听写 · 结束后请核对文字")
            self.emit(["action": "listening"])
        }
        speech.level = { value in self.meter.push(value) }
        speech.update = { self.transcript($0) }
        speech.finalized = { if self.continuous { self.finishPhrase() } }
        speech.ended = { message in
            self.meter.clear()
            self.silence?.invalidate()
            if self.continuous && !self.waiting { self.continuous = false }
            self.refresh(message)
            if self.field.isEditable { self.panel.makeFirstResponder(self.field) }
        }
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
        let code = RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey),
                                      EventHotKeyID(signature: 0x534b5944, id: 1),
                                      GetApplicationEventTarget(), 0, &hotkey)
        shortcut = code == noErr ? "⌃⌥P 显示或隐藏" : "快捷键被占用"
        let stopCode = RegisterEventHotKey(UInt32(kVK_ANSI_Period), UInt32(controlKey | optionKey),
                                         EventHotKeyID(signature: 0x534b5944, id: 2),
                                         GetApplicationEventTarget(), 0, &stopKey)
        if stopCode == noErr { shortcut += "  ·  ⌃⌥. 停止" }
        let voiceCode = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey),
                                          EventHotKeyID(signature: 0x534b5944, id: 3),
                                          GetApplicationEventTarget(), 0, &voiceKey)
        if voiceCode == noErr { shortcut += "  ·  ⌃⌥V 连续语音" }
        dock.title = "dsh-skydive"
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
        expand.title = " dsh-skydive"
        expand.target = self
        expand.action = #selector(show)
        SkydiveStyle.style(expand, symbol: "waveform", hint: "展开并开始语音")
        expand.font = .systemFont(ofSize: 14, weight: .semibold)
        expand.contentTintColor = SkydiveStyle.mint
        expand.layer?.backgroundColor = NSColor.clear.cgColor
        expand.frame = NSRect(x: 19, y: 5, width: 134, height: 38)
        surface.addSubview(expand)
        let dismiss = NSButton()
        dismiss.target = self
        dismiss.action = #selector(quit)
        SkydiveStyle.style(dismiss, symbol: "xmark", hint: "关闭浮条")
        dismiss.frame = NSRect(x: 160, y: 9, width: 30, height: 30)
        surface.addSubview(dismiss)
        if let screen = NSScreen.main?.visibleFrame {
            dock.setFrameOrigin(NSPoint(x: screen.midX - 101, y: screen.minY + 28))
        }
        refresh("点波形开始语音")
        dock.orderFrontRegardless()
        emit(["action": "ready", "shortcut": shortcut])
        DispatchQueue.global().async {
            while let line = readLine() {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                DispatchQueue.main.async { self.receive(obj) }
            }
            DispatchQueue.main.async { self.quit() }
        }
    }

    @objc func collapse() {
        if panel.isVisible { toggle() }
        dock.orderFrontRegardless()
    }

    @objc func show() {
        if dock.isVisible {
            let screen = dock.screen?.visibleFrame ?? dock.frame
            let x = max(screen.minX, min(screen.maxX - 600, dock.frame.midX - 300))
            panel.setFrameOrigin(NSPoint(x: x, y: min(screen.maxY - panel.frame.height, dock.frame.minY)))
            dock.orderOut(nil)
        }
        emit(["action": "expanded"])
        panel.makeKeyAndOrderFront(nil)
        if questionId == nil && text.isEmpty && !waiting && !observer.active && !speech.active {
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

    func toggle() {
        if panel.isVisible {
            endVoice()
            observer.stop()
            ink.hide()
            panel.orderOut(nil)
            emit(["action": "compact"])
        } else { show() }
    }

    func emit(_ data: [String: String]) {
        if var line = try? JSONSerialization.data(withJSONObject: data) {
            line.append(10)
            FileHandle.standardOutput.write(line)
        }
    }

    func refresh(_ message: String) {
        label.stringValue = questionId != nil && !speech.active ? "听写或打字后点回复 · 收起转到 DSH" : message
        label.toolTip = message
        live.title = continuous ? "关闭语音" : "连续语音"
        live.contentTintColor = continuous ? SkydiveStyle.mint : .white
        live.isEnabled = questionId == nil && (continuous || (!observer.active && !waiting && !speech.active))
        guide.title = observer.guiding ? "结束指导" : "看屏指导"
        guide.isEnabled = questionId == nil && (observer.guiding || (!observer.active && !waiting && !speech.active && !running))
        mic.title = speech.active && !continuous ? "结束" : "听写"
        watch.contentTintColor = observer.active ? SkydiveStyle.mint : .white
        watch.toolTip = observer.active ? "取消观察" : "变化后复查一次"
        field.isEditable = !waiting && !speech.active && !observer.active
        modes.isEnabled = questionId == nil && !running && !waiting && !observer.active
        fresh.isEnabled = modes.isEnabled
        send.title = questionId != nil ? "回复" : running ? "补充指令" : taskAction == "ask" ? "提问" : taskAction == "observe" ? "指路" : "执行"
        send.isEnabled = field.isEditable
        watch.isEnabled = questionId == nil && !running && !waiting && !speech.active && !observer.guiding
        mic.isEnabled = !waiting && !observer.active && !continuous
        stop.isEnabled = running || continuous || observer.active || waiting || speech.active
    }

    func layoutReply() {
        let visible = questionId == nil && !replyText.string.isEmpty
        replyScroll.isHidden = !visible
        replyTitle.isHidden = !visible
        var height: CGFloat = questionId != nil ? 256 : 186
        if visible {
            let measured = replyText.attributedString().boundingRect(
                with: NSSize(width: 540, height: 130), options: [.usesLineFragmentOrigin, .usesFontLeading])
            let lines = min(116, max(28, ceil(measured.height) + 8))
            replyScroll.frame.size.height = lines
            replyTitle.frame.origin.y = 188 + lines
            height = 220 + lines
        }
        var frame = panel.frame
        guard frame.height != height else { return }
        frame.size.height = height
        if let screen = panel.screen { frame.origin.y = min(frame.minY, screen.visibleFrame.maxY - height) }
        panel.setFrame(frame, display: true)
    }

    func receive(_ data: [String: Any]) {
        if let reply = data["reply"] as? String {
            replyTitle.stringValue = data["running"] as? Bool == true ? "Skydive  ·  正在回答" : "Skydive  ·  独立会话"
            if replyText.string != reply {
                let follow = replyText.string.isEmpty || replyScroll.contentView.bounds.maxY >= replyText.bounds.height - 10
                replyText.string = reply
                layoutReply()
                if follow { replyText.scrollToEndOfDocument(nil) }
            }
        }
        if let id = data["questionId"] as? String, let question = data["question"] as? String, panel.isVisible {
            endVoice()
            questionId = id
            questionLabel.stringValue = question
            questionLabel.frame = NSRect(x: 20, y: 184, width: 560, height: 64)
            questionLabel.isHidden = false
            layoutReply()
            field.placeholderString = "输入回答，或点听写后核对…"
            refresh("")
            return
        }
        if let id = data["dismissQuestion"] as? String, id == questionId {
            endVoice()
            questionId = nil
            questionLabel.isHidden = true
            questionLabel.stringValue = ""
            layoutReply()
            field.placeholderString = "说出任务，或点这里打字…"
            if data["answered"] as? Bool == true {
                field.stringValue = ""
                refresh("已回复 · DSH 继续执行")
            } else { refresh("问题已转回 DSH 或已取消") }
            return
        }
        if data["expand"] as? Bool == true && !panel.isVisible { show() }
        if let id = data["guideId"] as? String {
            guard id == guideId, observer.guiding else { return }
            guideId = nil
            observer.awaitingAnswer = false
            if data["failed"] as? Bool == true {
                return observer.stop(data["hint"] as? String ?? "指导失败")
            }
            guidance.answer(data)
            refresh("看屏指导 · 已分析第 "+String(guideCount)+" 张 · 画面变化时更新")
            return
        }
        if let state = data["running"] as? Bool, running != state {
            running = state
            if running { observer.stop() }
            if continuous && speech.active {
                refresh(running ? "正在听取调整指令 · 停顿后自动发送" : "正在听 · 停顿后自动发送")
            } else if !speech.active { refresh(running ? "DSH 正在执行" : "可继续提问或开始新任务") }
        }
        if let ok = data["ok"] as? Bool {
            waiting = false
            if ok && data["clear"] as? Bool == true { field.stringValue = "" }
            if !ok { continuous = false }
            if continuous && panel.isVisible && questionId == nil { listen() }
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
        if speech.active { return speech.stop() }
        prefix = field.stringValue
        speech.start()
        refresh("正在准备麦克风和语音识别…")
    }

    func listen() {
        prefix = ""
        speech.start()
        refresh("正在准备麦克风和语音识别…")
    }

    func endVoice() {
        continuous = false
        silence?.invalidate()
        speech.stop()
        refresh("已关闭语音 · 可直接打字")
        if field.isEditable { panel.makeFirstResponder(field) }
    }

    @objc func toggleLive() {
        if continuous { return endVoice() }
        guard live.isEnabled else { return }
        guard text.isEmpty else { return refresh("输入框中有草稿，请先发送或清空") }
        continuous = true
        listen()
    }

    func transcript(_ words: String) {
        field.stringValue = prefix + words
        guard continuous else { return }
        silence?.invalidate()
        let command = words.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        if ["停止", "停一下", "停止执行", "取消任务"].contains(command) {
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
            silence = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { _ in self.finishPhrase() }
        }
    }

    func finishPhrase() {
        guard continuous, !waiting, !text.isEmpty else { return }
        let command = text.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        let switches = ["自动模式": 0, "问答模式": 1, "指路模式": 2]
        if command == "新会话" || switches[command] != nil {
            field.stringValue = ""
            guard modes.isEnabled else {
                endVoice()
                return refresh("请先结束当前任务")
            }
            if let index = switches[command] {
                endVoice()
                modes.selectedSegment = index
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
            if guide.isEnabled { showGuide() }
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
        let alert = NSAlert()
        alert.messageText = "选择窗口后开始看屏指导"
        alert.informativeText = "所选窗口的截图会存入 DSH 附件并发送给 DeepSeek 账号的 Flash 模型。最多 2 分钟、12 张。"
        alert.addButton(withTitle: "选择窗口")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn, guide.isEnabled else { return }
        guideCount = 0
        observer.pick(guide: true)
        refresh("请选择要指导的窗口")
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
        refresh(["自动判断是否需要操作电脑", "只用对话回答 · 提示模型不使用工具", "请说明目标窗口和问题 · 提示模型只读观察"][modes.selectedSegment])
    }

    @objc func newSession() {
        guard fresh.isEnabled else { return }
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
        guard send.isEnabled else { return }
        if let id = questionId {
            guard !text.isEmpty, text.count <= 4000 else { return }
            send.isEnabled = false
            emit(["action":"answer", "questionId":id, "text":text])
            return
        }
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

connectToSkydiveHost()
let app = NSApplication.shared
let skydive = Skydive()
app.setActivationPolicy(.accessory)
app.delegate = skydive
app.run()
