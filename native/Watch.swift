import ScreenCaptureKit
import Foundation

// The system picker grants access to a single window. Only a small local
// luminance sample is compared. No screen pixels cross the helper pipe.
final class Watch: NSObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    private let picker = SCContentSharingPicker.shared
    private var stream: SCStream?
    private var previous: [UInt8]?
    private var timer: Timer?
    private(set) var active = false
    var ended: (String) -> Void = { _ in }
    var status: (String) -> Void = { _ in }
    var changed: () -> Void = {}

    func pick() {
        active = true
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        config.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? ""]
        picker.defaultConfiguration = config
        picker.add(self)
        picker.isActive = true
        picker.present()
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { _ in self.stop("观察已超时") }
    }

    func stop(_ message: String = "已取消观察") {
        guard active else { return }
        active = false
        timer?.invalidate()
        picker.remove(self)
        picker.isActive = false
        stream?.stopCapture(completionHandler: nil)
        stream = nil
        previous = nil
        ended(message)
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { self.stop() }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { self.stop(error.localizedDescription) }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async {
            guard self.active, self.stream == nil else { return }
            let config = SCStreamConfiguration()
            config.width = 160
            config.height = 100
            config.showsCursor = false
            config.minimumFrameInterval = CMTime(value: 1, timescale: 2)
            config.pixelFormat = kCVPixelFormatType_32BGRA
            let capture = SCStream(filter: filter, configuration: config, delegate: self)
            self.stream = capture
            do {
                try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
            } catch { return self.stop(error.localizedDescription) }
            capture.startCapture { error in
                DispatchQueue.main.async {
                    guard self.stream === capture else { return }
                    if let error { self.stop(error.localizedDescription) }
                    else { self.status("观察中 · 画面明显变化后复查一次 · 最长 2 分钟") }
                }
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { if stream === self.stream { self.stop(error.localizedDescription) } }
    }

    static func differs(_ before: [UInt8], _ after: [UInt8]) -> Bool {
        let count = zip(before, after).filter { abs(Int($0) - Int($1)) > 24 }.count
        return count > before.count / 25
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard stream === self.stream, let buffer = sampleBuffer.imageBuffer,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        var samples = [UInt8]()
        for y in stride(from: 0, to: CVPixelBufferGetHeight(buffer), by: 2) {
            let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to: UInt8.self)
            for x in stride(from: 0, to: CVPixelBufferGetWidth(buffer) * 4, by: 8) {
                samples.append(UInt8((Int(row[x]) + Int(row[x+1]) * 2 + Int(row[x+2])) / 4))
            }
        }
        guard let previous else { self.previous = samples; return }
        if Self.differs(previous, samples) {
            stop("检测到窗口变化")
            changed()
        }
    }
}
