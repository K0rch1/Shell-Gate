import Darwin
import Foundation

/// A kernel stream confined to this Mac. Production reads both ends
/// in-process. Only the integration test gives a peer to a child process.
final class LocalPair: @unchecked Sendable {
    let id = UUID()
    private let lock = NSLock()
    private var ends: (Int32, Int32)?
    private enum PipeError: Error { case unavailable }

    init() throws {
        var pair = [Int32](repeating: -1, count: 2)
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw PipeError.unavailable }
        var success = false
        defer {
            if !success { for fd in pair { Darwin.close(fd) } }
        }
        for fd in pair {
            var on: Int32 = 1
            guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0,
                  fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
                  setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout.size(ofValue: on))) == 0
            else { throw PipeError.unavailable }
        }
        ends = (pair[0], pair[1])
        success = true
    }

    deinit { close() }

    func exchange() -> Bool {
        lock.withLock {
            guard let (a, b) = ends else { return false }
            var message: UInt8 = 0xA7
            var received: UInt8 = 0
            var echoed: UInt8 = 0
            return send(a, &message, 1, 0) == 1
                && recv(b, &received, 1, 0) == 1 && received == message
                && send(b, &received, 1, 0) == 1
                && recv(a, &echoed, 1, 0) == 1 && echoed == message
        }
    }

    // Only short, pre-defined demo fragments can enter this path.
    // Treat partial I/O as failure. Never replay after an ambiguous send.
    func deliver(_ text: String, reader: SampleReader) -> Bool {
        lock.withLock {
            guard let (a, b) = ends else { return false }
            let bytes = Array(text.utf8)
            guard (1...512).contains(bytes.count) else { return false }
            let sent = bytes.withUnsafeBytes { send(a, $0.baseAddress, $0.count, 0) }
            guard sent == bytes.count else { return false }
            if reader == .peer { return true }
            var result = [UInt8](repeating: 0, count: sent)
            let count = result.withUnsafeMutableBytes { recv(b, $0.baseAddress, $0.count, 0) }
            return count == sent && result == bytes
        }
    }

    func close() {
        lock.withLock {
            guard let (a, b) = ends else { return }
            ends = nil
            for fd in [a, b] {
                _ = shutdown(fd, SHUT_RDWR)
                _ = Darwin.close(fd)
            }
        }
    }

    func duplicateReceiver() -> Int32? {
        lock.withLock {
            guard let (_, b) = ends else { return nil }
            let receiver = dup(b)
            return receiver < 0 ? nil : receiver
        }
    }
}
