import Foundation
import Darwin

public enum Runner {
    static func checkedBody(_ args:[String]) -> Data? {
        let cmd=process("/usr/bin/sandbox-exec",args)
        let pipe=Pipe()
        cmd.standardOutput=pipe
        let finished=DispatchSemaphore(value:0)
        cmd.terminationHandler = { _ in finished.signal() }
        do { try cmd.run() } catch { return nil }
        guard finished.wait(timeout:.now()+11) == .success else {
            if cmd.isRunning { cmd.terminate() }
            return nil
        }
        guard cmd.terminationReason == .exit,cmd.terminationStatus == 0,
              let data=try? pipe.fileHandleForReading.readToEnd(), data.count <= 1028,
              data.suffix(4) == Data("\n200".utf8) else { return nil }
        return data.dropLast(4)
    }
    static func process(_ path: String, _ arguments: [String]) -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "C",
                         "HOME": FileManager.default.homeDirectoryForCurrentUser.path]
        return p
    }

    @discardableResult
    public static func bounded(_ path: String, _ args: [String], seconds: Double = 6) -> Bool {
        let p = process(path, args)
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch { return false }
        guard done.wait(timeout: .now() + seconds) == .success else {
            if p.isRunning { p.terminate() }
            return false
        }
        return p.terminationReason == .exit && p.terminationStatus == 0
    }
}

public final class SSHTunnel: @unchecked Sendable {
    private let lock = NSLock()
    private let params: SSHParameters
    private let directory: URL
    private var master: LinkSupervisor?
    var profile: HostProfile { params.profile }
    private var invalid = false
    private var ready = false
    private let lost: @Sendable () -> Void

    public init(profile: HostProfile, key: URL, lost: @escaping @Sendable () -> Void = {}) throws {
        guard profile.valid else { throw GateError.invalid }
        self.lost = lost
        var template = Array("/private/tmp/ShellGate-XXXXXXXX".utf8CString)
        guard mkdtemp(&template) != nil else { throw GateError.unavailable }
        directory = URL(fileURLWithPath: String(decoding: template.dropLast().map { UInt8(bitPattern: $0) }, as: UTF8.self))
        params = SSHParameters(profile: profile, key: key, socket: directory.appendingPathComponent("m"),
                               hosts: directory.appendingPathComponent("host"))
        do {
            try Data(("shell-gate " + profile.hostKey + "\n").utf8).write(to: params.hosts, options: .withoutOverwriting)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw GateError.invalid
        }
    }

    deinit { stop() }

    public var connected: Bool { lock.withLock { ready && !invalid && master?.process.isRunning == true } }

    func renew() { lock.withLock { master?.renew() } }
    public func start(requireUI:Bool = false) throws {
        let watcher = try LinkSupervisor(params:params,requireUI:requireUI)
        let task = watcher.process
        task.terminationHandler = { [weak self] _ in
            guard let self else { return }
            let notify = self.lock.withLock {
                let wasReady = self.ready && !self.invalid
                self.ready = false
                return wasReady
            }
            if notify { self.lost() }
        }
        try lock.withLock {
            guard master == nil && !invalid else { throw GateError.lost }
            do { try watcher.start() } catch { throw GateError.host }
            master = watcher
        }
        let limit = ContinuousClock.now + .seconds(11)
        while task.isRunning && ContinuousClock.now < limit {
            if FileManager.default.fileExists(atPath: params.socket.path),
               Runner.bounded("/usr/bin/ssh", params.check, seconds: 2) {
                let active = lock.withLock {
                    ready = !invalid && task.isRunning
                    return ready
                }
                if active { return }
            }
            Thread.sleep(forTimeInterval: 0.08)
        }
        stop()
        throw GateError.host
    }

    public func stream(host: String, port: Int) throws -> SSHStream {
        guard connected, (1...65535).contains(port), host.utf8.count <= 253, !host.isEmpty,
              host.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46 })
        else { throw GateError.lost }
        guard let guardian = lock.withLock({ master }) else { throw GateError.lost }
        let channel = try SSHStream(arguments: params.forward(host, port: port), guardian:guardian)
        guard connected else { channel.close(); throw GateError.lost }
        return channel
    }

    public func stop() {
        let task: LinkSupervisor? = lock.withLock {
            if invalid { return nil }
            invalid = true
            ready = false
            defer { master = nil }
            return master
        }
        task?.close()
        try? FileManager.default.removeItem(at: directory)
    }
}

public final class SSHStream: @unchecked Sendable {
    let fd: Int32
    private let task: Process
    private let lock = NSLock()
    private var ended = false
    private let guardian: LinkSupervisor
    private var slot:UInt8?
    func guardClient(_ client:Int32) -> Bool {
        lock.withLock {
            guard !ended, slot == nil, let registered = guardian.protect(client) else { return false }
            slot = registered
            return true
        }
    }
    init(arguments: [String],guardian: LinkSupervisor) throws {
        self.guardian = guardian
        var pair = [Int32](repeating: -1, count: 2)
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw GateError.unavailable }
        fd = pair[0]
        task = Runner.process("/usr/bin/ssh", arguments)
        LocalSocket.prepare(fd)
        let handle = FileHandle(fileDescriptor: pair[1], closeOnDealloc: true)
        defer { try? handle.close() }
        task.standardInput = handle
        task.standardOutput = handle
        do { try task.run() }
        catch { Darwin.close(fd); throw GateError.lost }
    }

    deinit { close() }
    func interrupt() { lock.withLock { if !ended { Darwin.shutdown(fd, SHUT_RDWR) } } }
    public func close() {
        lock.withLock {
            guard !ended else { return }
            ended = true
            if let slot { guardian.release(slot) }
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
            if task.isRunning { task.terminate() }
        }
    }
}
