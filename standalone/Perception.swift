import Foundation

// The host alias and command are fixed. No user or model text becomes a shell argument.
enum Perception {
    static func read(_ question: String, image: String? = nil, audio: String? = nil) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = ["-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=7",
                             "-o", "ServerAliveInterval=10", "-o", "ServerAliveCountMax=2",
                             "ubuntu", "python3 ~/skydive-mini/request.py"]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        var payload = ["prompt":question]
        payload["image"] = image
        payload["audio"] = audio
        let bytes = try JSONSerialization.data(withJSONObject:payload)
        guard bytes.count <= 10_000_000 else { throw Issue("画面过大，请缩小窗口后重试") }
        try Task.checkCancellation()
        try process.run()
        return try await withTaskCancellationHandler {
            if Task.isCancelled { if process.isRunning { process.terminate() }; throw CancellationError() }
            do {
                try input.fileHandleForWriting.write(contentsOf:bytes)
                try input.fileHandleForWriting.close()
            } catch {
                if process.isRunning { process.terminate() }
                throw Issue("无法向 Ubuntu 传送请求，请检查 SSH 连接")
            }
            let result = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if Task.isCancelled { if process.isRunning { process.terminate() }; throw CancellationError() }
            guard process.terminationStatus == 0,
                  let json = try? JSONSerialization.jsonObject(with:result) as? [String:String],
                  let answer = json["text"] else {
                throw Issue("MiniCPM 未响应。请检查 ssh ubuntu 与 skydive-mini 服务。")
            }
            return answer
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
