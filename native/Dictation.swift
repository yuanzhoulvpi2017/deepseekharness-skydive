import AVFoundation
import Speech

final class Dictation {
    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var installed = false
    private var timeout: Timer?
    private(set) var active = false
    var started: () -> Void = {}
    var finalized: () -> Void = {}
    var level: (CGFloat) -> Void = { _ in }
    var update: (String) -> Void = { _ in }
    var ended: (String) -> Void = { _ in }

    func stop(_ message: String = "已结束听写，请核对文字") {
        guard active else { return }
        active = false
        generation += 1
        timeout?.invalidate()
        engine.stop()
        if installed { engine.inputNode.removeTap(onBus: 0) }
        installed = false
        task?.cancel()
        task = nil
        ended(message)
    }

    func start() {
        guard !active else { return }
        active = true
        generation += 1
        let id = generation
        SFSpeechRecognizer.requestAuthorization { auth in
            DispatchQueue.main.async {
                guard id == self.generation else { return }
                guard auth == .authorized else { return self.stop("请在系统设置中允许语音识别") }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        guard id == self.generation else { return }
                        guard granted else { return self.stop("请在系统设置中允许麦克风") }
                        self.listen(id)
                    }
                }
            }
        }
    }

    private func listen(_ id: Int) {
        guard let recognizer,
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            return stop("本机中文听写不可用，请用 DSH 语音输入")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.contextualStrings = ["创作中心", "创作者中心", "哔哩哔哩", "B站", "看屏指导", "关闭语音", "自动模式", "问答模式", "指路模式", "新会话"]
        request.shouldReportPartialResults = true
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return stop("找不到麦克风") }
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            let sum = samples.reduce(Float(0)) { $0 + $1 * $1 }
            let amplitude = CGFloat(sqrt(sum / Float(samples.count))) * 9
            DispatchQueue.main.async {
                if self.generation == id { self.level(amplitude) }
            }
        }
        installed = true
        do { try engine.start() } catch { return stop(error.localizedDescription) }
        task = recognizer.recognitionTask(with: request) { result, error in
            DispatchQueue.main.async {
                guard id == self.generation else { return }
                if let result { self.update(result.bestTranscription.formattedString) }
                if let error { self.stop(error.localizedDescription) }
                else if result?.isFinal == true { self.finalized(); self.stop() }
            }
        }
        started()
        timeout = Timer.scheduledTimer(withTimeInterval: 55, repeats: false) { _ in self.stop() }
    }
}
