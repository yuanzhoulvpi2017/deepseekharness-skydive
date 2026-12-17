import ScreenCaptureKit
import Foundation
import CoreImage

// Local change detection remains separate from opt-in screenshot guidance.
final class Watch: NSObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    private let picker = SCContentSharingPicker.shared
    private var stream: SCStream?
    private var previous: [UInt8]?
    private var timer: Timer?
    private(set) var active = false
    var ended: (String) -> Void = { _ in }
    var status: (String) -> Void = { _ in }
    var changed: () -> Void = {}

    private let context = CIContext()
    private(set) var guiding = false
    private var latest: CVPixelBuffer?
    private var followTimer: Timer?
    var frame: (Data) -> Void = { _ in }
    var awaitingAnswer = false
    private var sourceID: CGWindowID?
    private var imageCurrent = false
    var targetID: CGWindowID? { imageCurrent ? sourceID : nil }
    private(set) var targetSize: CGSize = .zero
    var screenChanged: () -> Void = {}

    func pick(guide: Bool = false) {
        guiding = guide
        awaitingAnswer = false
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
        followTimer?.invalidate()
        latest = nil
        guiding = false
        sourceID = nil
        imageCurrent = false
        targetSize = .zero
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
            let size = filter.contentRect.size
            if self.guiding, #available(macOS 15.2, *), filter.includedWindows.count == 1 {
                self.sourceID = filter.includedWindows[0].windowID
                self.targetSize = size
            }
            let ratio = min(1, 1200 / max(1, size.width, size.height))
            config.width = self.guiding ? max(2, Int(size.width * ratio)) : 160
            config.height = self.guiding ? max(2, Int(size.height * ratio)) : 100
            config.ignoreShadowsSingleWindow = true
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
                    else if self.guiding {
                        self.followTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
                            self.checkFrame()
                        }
                        self.checkFrame()
                    } else { self.status("观察中 · 画面明显变化后复查一次 · 最长 2 分钟") }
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
              let entries = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let values = entries.first,
              let status = values[SCStreamFrameInfo.status] as? Int,
              status == SCFrameStatus.complete.rawValue else { return }
        latest = buffer
        if !guiding || previous == nil { checkFrame() }
        else if imageCurrent, let previous, let samples = sample(buffer), Self.differs(previous, samples) {
            imageCurrent = false
            screenChanged()
        }
    }

    private func sample(_ buffer: CVPixelBuffer) -> [UInt8]? {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        var samples = [UInt8]()
        for y in stride(from: 0, to: height, by: max(1, height / 60)) {
            let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to: UInt8.self)
            for x in stride(from: 0, to: width * 4, by: 4 * max(1, width / 100)) {
                samples.append(UInt8((Int(row[x]) + Int(row[x+1]) * 2 + Int(row[x+2])) / 4))
            }
        }
        return samples
    }

    private func checkFrame() {
        guard !awaitingAnswer, let buffer = latest, let samples = sample(buffer) else { return }
        latest = nil
        if let previous, !Self.differs(previous, samples) { return }
        let first = previous == nil
        previous = samples
        if guiding {
            imageCurrent = true
            screenChanged()
            let image = CIImage(cvPixelBuffer: buffer)
            guard let jpeg = context.jpegRepresentation(of: image, colorSpace: CGColorSpaceCreateDeviceRGB(),
                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.8])
                else { return stop("无法转换画面") }
            awaitingAnswer = true
            frame(jpeg)
        } else if !first {
            stop("检测到窗口变化")
            changed()
        }
    }
}
