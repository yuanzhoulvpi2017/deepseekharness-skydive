import AppKit
import Carbon

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class Pilot: NSObject, NSApplicationDelegate {
    let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 128),
                      styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView],
                      backing: .buffered, defer: false)
    let field = NSTextField()
    let label = NSTextField(labelWithString: "")
    let mic = NSButton()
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
        panel.standardWindowButton(.closeButton)?.target = self
        panel.standardWindowButton(.closeButton)?.action = #selector(quit)
        let title = NSTextField(labelWithString: "Pilot")
        title.font = .boldSystemFont(ofSize: 14)
        title.frame = NSRect(x: 56, y: 98, width: 48, height: 20)
        label.frame = NSRect(x: 108, y: 97, width: 437, height: 20)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        field.frame = NSRect(x: 16, y: 54, width: 528, height: 32)
        field.bezelStyle = .roundedBezel
        field.font = .systemFont(ofSize: 16)
        field.placeholderString = "告诉我在哪个应用里做什么…"
        field.target = self
        field.action = #selector(submit)
        for view in [title, label, field] { panel.contentView?.addSubview(view) }
        for (button, text, action, x, width) in [
            (mic, "中文听写", #selector(dictate), 14, 100),
            (watch, "变化后复查一次", #selector(observe), 118, 150),
            (stop, "停止本轮", #selector(cancelTurn), 330, 104),
            (send, "执行", #selector(submit), 438, 108)
        ] {
            button.title = text
            button.frame = NSRect(x: x, y: 12, width: width, height: 32)
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            panel.contentView?.addSubview(button)
        }
        send.bezelColor = .controlAccentColor
        speech.update = { text in self.field.stringValue = self.prefix + text }
        speech.ended = { message in self.refresh(message) }
        observer.ended = { message in self.refresh(message) }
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
        panel.makeFirstResponder(field)
    }

    func toggle() {
        if panel.isVisible && hotkey != nil {
            speech.stop()
            observer.stop()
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
        mic.title = speech.active ? "结束听写" : "中文听写"
        watch.title = observer.active ? "取消观察" : "变化后复查一次"
        field.isEditable = !waiting && !speech.active && !observer.active
        send.title = running ? "补充指令" : "执行"
        send.isEnabled = field.isEditable
        watch.isEnabled = !running && !waiting && !speech.active
        mic.isEnabled = !waiting && !observer.active
        stop.isEnabled = running
    }

    func receive(_ data: [String: Any]) {
        if let state = data["running"] as? Bool, running != state {
            running = state
            if running { observer.stop() }
            if !speech.active { refresh(running ? "DSH 正在执行" : shortcut) }
        }
        if let ok = data["ok"] as? Bool {
            waiting = false
            if ok && data["clear"] as? Bool == true { field.stringValue = "" }
            refresh(data["message"] as? String ?? shortcut)
        }
    }

    @objc func quit() {
        speech.stop()
        observer.stop()
        NSApp.terminate(nil)
    }

    @objc func dictate() {
        if speech.active { return speech.stop() }
        prefix = field.stringValue
        speech.start()
        refresh("本机听写 · 结束后请核对文字")
    }

    @objc func observe() {
        if observer.active { return observer.stop() }
        guard !text.isEmpty, text.count <= 4000 else { return refresh("请先填写目标应用和复查问题，例如 Safari 下载完成了吗？") }
        observer.pick()
        refresh("请选择目标窗口，变化后自动发送此问题")
    }

    var text: String { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    @objc func submit() {
        guard send.isEnabled else { return }
        post(running ? "steer" : "execute")
    }

    func interrupt() {
        if running || waiting { cancelTurn() }
        else {
            observer.stop()
            speech.stop()
        }
    }

    @objc func cancelTurn() {
        speech.stop()
        observer.stop()
        emit(["action": "stop"])
        refresh("正在请求停止…")
    }

    func post(_ action: String) {
        guard !text.isEmpty, text.count <= 4000 else { return refresh("请输入 1 到 4000 字的指令") }
        waiting = true
        refresh("正在提交…")
        emit(["action": action, "text": text])
    }
}

let app = NSApplication.shared
let pilot = Pilot()
app.setActivationPolicy(.accessory)
app.delegate = pilot
app.run()
