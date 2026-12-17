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

final class Pilot: NSObject, NSApplicationDelegate {
    let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 186),
                      styleMask: [.borderless, .nonactivatingPanel],
                      backing: .buffered, defer: false)
    let ink = Ink()
    let meter = VoiceMeter(frame: NSRect(x: 478, y: 144, width: 66, height: 24))
    let field = CommandField()
    let label = NSTextField(labelWithString: "")
    let mic = NSButton()
    let live = NSButton()
    let guide = NSButton()
    let guidance = Guidance()
    var guideId: String?
    var guideCount = 0
    var continuous = false
    var silence: Timer?
    var voiceKey: EventHotKeyRef?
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
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 186))
        root.wantsLayer = true
        root.layer?.backgroundColor = PilotStyle.background.cgColor
        root.layer?.cornerRadius = 22
        root.layer?.borderWidth = 1
        root.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        panel.contentView = root
        let logo = NSImageView(frame: NSRect(x: 16, y: 139, width: 34, height: 34))
        logo.image = NSImage(named: "Pilot")
        logo.wantsLayer = true
        logo.layer?.cornerRadius = 9
        logo.layer?.masksToBounds = true
        let title = NSTextField(labelWithString: "Pilot")
        title.font = .systemFont(ofSize: 17, weight: .bold)
        title.frame = NSRect(x: 58, y: 144, width: 46, height: 24)
        label.frame = NSRect(x: 110, y: 146, width: 358, height: 19)
        label.font = .systemFont(ofSize: 12)
        label.textColor = PilotStyle.secondary
        label.lineBreakMode = .byTruncatingTail
        field.frame = NSRect(x: 16, y: 91, width: 568, height: 34)
        field.bezelStyle = .roundedBezel
        field.controlSize = .large
        field.backgroundColor = NSColor(srgbRed: 0.09, green: 0.18, blue: 0.18, alpha: 1)
        field.font = .systemFont(ofSize: 17)
        field.placeholderString = "说出或输入任务，例如在浏览器里查找这周的天气"
        field.beginTyping = { [weak self] in
            if self?.speech.active == true { self?.endVoice() }
        }
        field.target = self
        field.action = #selector(submit)
        field.focusRingType = .none
        let note = NSTextField(labelWithString: "连续语音停顿后自动发送  ·  说“停止”打断任务  ·  说“关闭语音”结束聆听")
        note.font = .systemFont(ofSize: 11)
        note.textColor = PilotStyle.secondary
        note.frame = NSRect(x: 18, y: 12, width: 560, height: 18)
        for view in [logo, title, label, meter, field, note] { root.addSubview(view) }
        func control(_ button: NSButton, _ text: String, _ symbol: String, _ hint: String,
                     _ action: Selector, _ x: Int, _ width: Int) {
            button.title = text
            button.frame = NSRect(x: x, y: 41, width: width, height: 34)
            button.target = self
            button.action = action
            PilotStyle.style(button, symbol: symbol, hint: hint)
            root.addSubview(button)
        }
        control(mic, "听写", "mic", "听写后手动确认", #selector(dictate), 16, 80)
        control(live, "连续语音", "waveform", "连续语音 · 停顿后发送", #selector(toggleLive), 102, 112)
        control(guide, "看屏指导", "viewfinder", "选择窗口并查看指引", #selector(showGuide), 220, 100)
        control(watch, "", "eye", "画面变化后复查一次", #selector(observe), 326, 38)
        control(NSButton(), "", "pencil.tip", "在桌面画线和标注", #selector(drawOnScreen), 370, 38)
        control(stop, "停止", "stop.fill", "停止本轮", #selector(cancelTurn), 414, 72)
        control(send, "执行", "arrow.up", "提交当前任务", #selector(submit), 492, 92)
        let close = NSButton()
        control(close, "", "xmark", "关闭悬浮窗", #selector(quit), 554, 30)
        close.frame = NSRect(x: 554, y: 141, width: 30, height: 30)
        send.layer?.backgroundColor = PilotStyle.mint.cgColor
        send.contentTintColor = PilotStyle.background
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
                  id.signature == 0x50494c54 else { return OSStatus(eventNotHandledErr) }
            if id.id == 1 { pilot.toggle() }
            if id.id == 2 { pilot.interrupt() }
            if id.id == 3 { pilot.voiceShortcut() }
            return noErr
        }, 1, &event, nil, nil)
        let code = RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey),
                                      EventHotKeyID(signature: 0x50494c54, id: 1),
                                      GetApplicationEventTarget(), 0, &hotkey)
        shortcut = code == noErr ? "⌃⌥P 显示或隐藏" : "快捷键被占用"
        let stopCode = RegisterEventHotKey(UInt32(kVK_ANSI_Period), UInt32(controlKey | optionKey),
                                         EventHotKeyID(signature: 0x50494c54, id: 2),
                                         GetApplicationEventTarget(), 0, &stopKey)
        if stopCode == noErr { shortcut += "  ·  ⌃⌥. 停止" }
        let voiceCode = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey),
                                          EventHotKeyID(signature: 0x50494c54, id: 3),
                                          GetApplicationEventTarget(), 0, &voiceKey)
        if voiceCode == noErr { shortcut += "  ·  ⌃⌥V 连续语音" }
        panel.center()
        refresh(shortcut)
        show()
        emit(["action": "ready", "shortcut": shortcut])
        DispatchQueue.global().async {
            while let line = readLine() {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                DispatchQueue.main.async { self.receive(obj) }
            }
            DispatchQueue.main.async { self.quit() }
        }
    }

    func show() {
        panel.makeKeyAndOrderFront(nil)
        if text.isEmpty && !waiting && !observer.active && !speech.active {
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
        } else { show() }
    }

    func emit(_ data: [String: String]) {
        if var line = try? JSONSerialization.data(withJSONObject: data) {
            line.append(10)
            FileHandle.standardOutput.write(line)
        }
    }

    func refresh(_ message: String) {
        label.stringValue = message
        label.toolTip = message
        live.title = continuous ? "关闭语音" : "连续语音"
        live.contentTintColor = continuous ? PilotStyle.mint : .white
        live.isEnabled = continuous || (!observer.active && !waiting && !speech.active)
        guide.title = observer.guiding ? "结束指导" : "看屏指导"
        guide.isEnabled = observer.guiding || (!observer.active && !waiting && !speech.active && !running)
        mic.title = speech.active && !continuous ? "结束" : "听写"
        watch.contentTintColor = observer.active ? PilotStyle.mint : .white
        watch.toolTip = observer.active ? "取消观察" : "变化后复查一次"
        field.isEditable = !waiting && !speech.active && !observer.active
        send.title = running ? "补充指令" : "执行"
        send.isEnabled = field.isEditable
        watch.isEnabled = !running && !waiting && !speech.active && !observer.guiding
        mic.isEnabled = !waiting && !observer.active && !continuous
        stop.isEnabled = running || continuous || observer.active || waiting || speech.active
    }

    func receive(_ data: [String: Any]) {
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
            } else if !speech.active { refresh(running ? "DSH 正在执行" : shortcut) }
        }
        if let ok = data["ok"] as? Bool {
            waiting = false
            if ok && data["clear"] as? Bool == true { field.stringValue = "" }
            if !ok { continuous = false }
            if continuous && panel.isVisible { listen() }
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
        post(running ? "steer" : "execute")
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
        post(running ? "steer" : "execute")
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

connectToPilotHost()
let app = NSApplication.shared
let pilot = Pilot()
app.setActivationPolicy(.accessory)
app.delegate = pilot
app.run()
