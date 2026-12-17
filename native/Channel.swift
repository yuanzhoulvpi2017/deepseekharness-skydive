import Foundation
import Darwin

// LaunchServices starts the app independently of the DSH process. Reconnect
// the line protocol over a socket in the host's private temporary directory.
func connectToSkydiveHost() {
    guard let index = CommandLine.arguments.firstIndex(of: "--skydive-channel"),
          index + 1 < CommandLine.arguments.count else { exit(1) }
    let path = CommandLine.arguments[index + 1]
    var address = sockaddr_un()
    let bytes = path.utf8CString
    guard path.hasPrefix("/private/tmp/skydive-"), path.hasSuffix("/socket"),
          bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { exit(1) }
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &address.sun_path) { target in
        target.copyBytes(from: bytes.map { UInt8(bitPattern: $0) })
    }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { exit(1) }
    let result = withUnsafePointer(to: &address) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard result == 0, dup2(fd, STDIN_FILENO) >= 0, dup2(fd, STDOUT_FILENO) >= 0 else { exit(1) }
    if fd > STDOUT_FILENO { close(fd) }
}
