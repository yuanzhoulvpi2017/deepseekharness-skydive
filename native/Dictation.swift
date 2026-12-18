import AVFoundation
import Speech
import Accelerate

final class Dictation {
    #if STANDALONE
    var useMini = false
    var pause = 1.4
    private let remote = RemoteSpeech()
    #endif
    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var installed = false
    private var timeout: Timer?
    private(set) var active = false
    var level: (CGFloat) -> Void = { _ in }
    var started: () -> Void = {}
    var finalized: () -> Void = {}
    var update: (String) -> Void = { _ in }
    var ended: (String, Bool) -> Void = { _, _ in }

    func stop(_ message: String = "已结束听写，请核对文字", renewable: Bool = false) {
        guard active else { return }
        active = false
        generation += 1
        timeout?.invalidate()
        #if STANDALONE
        remote.stop()
        #endif
        engine.stop()
        if installed { engine.inputNode.removeTap(onBus: 0) }
        installed = false
        task?.cancel()
        task = nil
        ended(message, renewable)
    }

    func start() {
        guard !active else { return }
        active = true
        generation += 1
        let id = generation
        #if STANDALONE
        if useMini {
            AVCaptureDevice.requestAccess(for:.audio) { granted in
                DispatchQueue.main.async {
                    guard id == self.generation else { return }
                    guard granted else { return self.stop("请在系统设置中允许麦克风") }
                    do { try self.remote.listen(self,pause:self.pause) }
                    catch { self.stop(error.localizedDescription) }
                }
            }
            return
        }
        #endif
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
            return stop("本机中文听写不可用，请检查系统听写和中文语音包，或改用键盘")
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
            guard buffer.frameLength > 0, let samples = buffer.floatChannelData?[0] else { return }
            var rms: Float = 0
            vDSP_rmsqv(samples, 1, &rms, vDSP_Length(buffer.frameLength))
            let value = CGFloat(min(1, max(0, (20 * log10(max(rms, 0.00001)) + 52) / 35)))
            DispatchQueue.main.async {
                if id == self.generation { self.level(value) }
            }
        }
        installed = true
        do { try engine.start() } catch { return stop(error.localizedDescription) }
        task = recognizer.recognitionTask(with: request) { result, error in
            DispatchQueue.main.async {
                guard id == self.generation else { return }
                if let result { self.update(result.bestTranscription.formattedString) }
                guard id == self.generation else { return }
                if let error { self.stop(error.localizedDescription, renewable: true) }
                else if result?.isFinal == true {
                    self.finalized()
                    if id == self.generation { self.stop(renewable: true) }
                }
            }
        }
        started()
        timeout = Timer.scheduledTimer(withTimeInterval: 55, repeats: false) { _ in
            if id == self.generation { self.stop(renewable: true) }
        }
    }
}
