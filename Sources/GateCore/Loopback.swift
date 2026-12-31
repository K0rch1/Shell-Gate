import Foundation
import Darwin

public enum LocalSocket {
    static func prepare(_ fd: Int32) {
        var flag: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &flag, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    }

    static func address(_ port: UInt16) -> sockaddr_in {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        return addr
    }

    public static func connect(_ port: UInt16) throws -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw GateError.unavailable }
        prepare(fd)
        var addr = address(port)
        let status = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard status == 0 else { Darwin.close(fd); throw GateError.unavailable }
        return fd
    }

    static func sendAll(_ fd: Int32, _ buffer: UnsafeRawBufferPointer) -> Bool {
        guard let start = buffer.baseAddress else { return false }
        var sent = 0
        while sent < buffer.count {
            let n = send(fd, start.advanced(by: sent), buffer.count - sent, 0)
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { return false }
            sent += n
        }
        return true
    }

    public static func write(_ fd: Int32, _ bytes: Data) -> Bool {
        bytes.withUnsafeBytes { sendAll(fd, $0) }
    }
}

private final class Flow: @unchecked Sendable {
    let fd: Int32
    private let lock = NSLock()
    private var blocked = false
    private var remote: SSHStream?
    init(_ fd: Int32) {
        self.fd = fd
        LocalSocket.prepare(fd)
    }

    // Shutdown releases blocked reads/writes. Only the worker closes its files.
    func revoke() {
        lock.withLock {
            guard !blocked else { return }
            blocked = true
            Darwin.shutdown(fd, SHUT_RDWR)
            remote?.interrupt()
        }
    }
    func finish() {
        revoke()
        remote?.close()
        Darwin.close(fd)
    }

    private func readRequest() -> String? {
        let limit = ContinuousClock.now + .seconds(5)
        var request = Data()
        var buf = [UInt8](repeating: 0, count: 1024)
        while request.count < 16384 && ContinuousClock.now < limit {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&pfd, 1, 5000) > 0 else { return nil }
            let n = recv(fd, &buf, buf.count, 0)
            guard n > 0 else { return nil }
            request.append(contentsOf: buf.prefix(n))
            if request.suffix(4).elementsEqual([13,10,13,10]) { return ConnectRequest.parse(request) }
        }
        return nil
    }

    func forward(using provider: LoopbackBridge.Provider?, replied: () -> Void) {
        guard let name = readRequest(), let provider, !lock.withLock({ blocked }),
              let peer = try? provider(name) else {
            _ = LocalSocket.write(fd, Data("HTTP/1.1 403 Forbidden\r\nConnection: close\r\nContent-Length: 0\r\n\r\n".utf8))
            return
        }
        guard peer.guardClient(fd),
              lock.withLock({ if blocked { return false }; remote = peer; return true }) else { peer.close(); return }
        guard LocalSocket.write(fd, Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8)) else { return }
        var polls = [fd, peer.fd].map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        var buffer = [UInt8](repeating: 0, count: 32768)
        var sent = false
        var reported = false
        while !lock.withLock({ blocked }) {
            let count = poll(&polls, 2, -1)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { return }
            for i in 0...1 where polls[i].revents != 0 {
                let n = recv(polls[i].fd, &buffer, buffer.count, 0)
                if n <= 0 || lock.withLock({ blocked }) { return }
                let passed = buffer.withUnsafeBytes {
                    LocalSocket.sendAll(polls[1-i].fd, UnsafeRawBufferPointer(rebasing: $0[..<n]))
                }
                if !passed { return }
                if i == 0 { sent = true }
                if sent && !reported && i == 1 { reported = true; replied() }
            }
        }
    }
}

public final class LoopbackBridge: @unchecked Sendable {
    public typealias Provider = @Sendable (String) throws -> SSHStream
    public let port: UInt16
    private let lock = NSLock()
    private var flows: [UUID: Flow] = [:]
    private var provider: Provider?
    private let listener: DispatchSourceRead
    private var closed = false
    private var received = false
    private var epoch = UUID()
    public var hasResponse: Bool { lock.withLock { received } }

    public init() throws {
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { throw GateError.unavailable }
        var success = false
        defer { if !success { Darwin.close(sock) } }
        LocalSocket.prepare(sock)
        var addr = LocalSocket.address(0)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let status = withUnsafeMutablePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { address -> Bool in
                Darwin.bind(sock, address, length) == 0 && listen(sock, 24) == 0 &&
                getsockname(sock, address, &length) == 0
            }
        }
        guard status, fcntl(sock, F_SETFL, O_NONBLOCK) == 0 else { throw GateError.unavailable }
        port = UInt16(bigEndian: addr.sin_port)
        listener = DispatchSource.makeReadSource(fileDescriptor: sock, queue: DispatchQueue(label:"local.shellgate.accept"))
        listener.setEventHandler { [weak self] in
            while let self {
                let fd = accept(sock, nil, nil)
                if fd < 0 { return }
                _ = fcntl(fd, F_SETFL, 0)
                self.acceptClient(fd)
            }
        }
        listener.setCancelHandler { Darwin.close(sock) }
        listener.activate()
        success = true
    }
    deinit { shutdown() }

    private func acceptClient(_ fd: Int32) {
        let id = UUID()
        let flow = Flow(fd)
        lock.lock()
        guard !closed, flows.count < 36 else { lock.unlock(); flow.finish(); return }
        let permitted = provider
        let stamp = epoch
        flows[id] = flow
        lock.unlock()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            flow.forward(using: permitted) { self?.reportIfCurrent(stamp) }
            self?.remove(id)
            flow.finish()
        }
    }
    private func remove(_ id: UUID) { lock.withLock { flows[id] = nil } }
    private func reportIfCurrent(_ stamp: UUID) {
        lock.withLock { if stamp == epoch && provider != nil && !closed { received = true } }
    }
    public func enable(_ accept: @escaping Provider) {
        lock.withLock { if !closed { provider = accept } }
    }
    public func revoke() {
        lock.withLock {
            provider = nil
            epoch = UUID()
            received = false
            for flow in flows.values { flow.revoke() }
        }
    }
    public func shutdown() {
        lock.withLock { closed = true }
        listener.cancel()
        revoke()
    }
}
