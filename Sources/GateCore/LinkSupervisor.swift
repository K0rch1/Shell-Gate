import Darwin
import Foundation
import SocketGuard

/// Route the SSH master's lifetime through a private socket pair. No shell,
/// no external control port, and no pid obtained from outside this process.
final class LinkSupervisor: @unchecked Sendable {
    struct Recipe: Codable {
        let directory: String
        let keyPath: String
        let profile: HostProfile
    }
    private let lock = NSLock()
    private var writer: Int32 = -1
    private var slots = Set<UInt8>()
    private let timer:DispatchSourceTimer
    private var approvedUntil:ContinuousClock.Instant?
    let process: Process
    init(params:SSHParameters,requireUI:Bool) throws {
        timer = DispatchSource.makeTimerSource(queue:requireUI ? .main : DispatchQueue(label:"local.shellgate.pulse"))
        guard let executable = Bundle.main.executableURL else { throw GateError.unavailable }
        process = Runner.process(executable.path,["--watch-transport"])
        let recipe = Recipe(directory:params.socket.deletingLastPathComponent().path,
                            keyPath:params.key.path,profile:params.profile)
        let data = try JSONEncoder().encode(recipe)
        guard data.count < 8192 else { throw GateError.invalid }
        var pair = [Int32](repeating:-1,count:2)
        guard socketpair(AF_UNIX,SOCK_STREAM,0,&pair) == 0 else { throw GateError.unavailable }
        LocalSocket.prepare(pair[0])
        LocalSocket.prepare(pair[1])
        let input = FileHandle(fileDescriptor:pair[1],closeOnDealloc:true)
        process.standardInput = input
        var count = UInt32(data.count).bigEndian
        let header = withUnsafeBytes(of:&count) { Data($0) }
        guard LocalSocket.write(pair[0],header+data) else {
            Darwin.close(pair[0])
            throw GateError.unavailable
        }
        writer = pair[0]
        timer.schedule(deadline:.now() + .seconds(1),repeating:.seconds(1),leeway:.milliseconds(150))
        timer.setEventHandler { [weak self] in self?.pulse() }
        timer.activate()
    }
    func start() throws {
        defer { try? (process.standardInput as? FileHandle)?.close() }
        try process.run()
    }
    func renew() {
        lock.withLock {
            let now = ContinuousClock.now
            if let approvedUntil, now >= approvedUntil { closeLocked(); return }
            approvedUntil = now + .seconds(60)
        }
    }
    private func pulse() {
        lock.withLock {
            guard writer >= 0 else { return }
            if let approvedUntil, ContinuousClock.now >= approvedUntil { closeLocked(); return }
            var byte:UInt8 = 0
            if send(writer,&byte,1,MSG_DONTWAIT) != 1 { closeLocked() }
        }
    }
    func protect(_ fd:Int32) -> UInt8? {
        lock.withLock {
            guard writer >= 0, let slot = (UInt8(1)...96).first(where:{ !slots.contains($0) }) else { return nil }
            guard sg_send_fd(writer,slot,fd) == 1 else { closeLocked(); return nil }
            slots.insert(slot)
            return slot
        }
    }
    func release(_ slot:UInt8) {
        lock.withLock {
            guard writer >= 0, slots.remove(slot) != nil else { return }
            var tag = slot | 128
            if send(writer,&tag,1,MSG_DONTWAIT) != 1 { closeLocked() }
        }
    }
    private func closeLocked() {
        guard writer >= 0 else { return }
        timer.cancel()
        Darwin.shutdown(writer,SHUT_RDWR)
        Darwin.close(writer)
        writer = -1
    }
    func close() { lock.withLock { closeLocked() } }
    deinit { close() }
}

public enum GuardProcess {
    /// This child has no UI. It cannot start a command other than the system SSH master.
    public static func run() -> Int32 {
        let parent = getppid()
        guard parent > 1 else { return 1 }
        var size:UInt32 = 0
        var timeout = timeval(tv_sec:5,tv_usec:0)
        guard setsockopt(0,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size)) == 0,
              recv(0,&size,4,MSG_WAITALL) == 4 else { return 1 }
        let n = Int(UInt32(bigEndian:size))
        guard (1..<8192).contains(n) else { return 1 }
        var bytes=[UInt8](repeating:0,count:n)
        guard recv(0,&bytes,n,MSG_WAITALL) == n,
              let plan = try? JSONDecoder().decode(LinkSupervisor.Recipe.self,from:Data(bytes)),
              plan.profile.valid,plan.keyPath.hasPrefix("/"),
              plan.directory.range(of:#"\A/private/tmp/ShellGate-[A-Za-z0-9]{8}\z"#,options:.regularExpression) != nil
        else { return 1 }
        let dir = URL(fileURLWithPath:plan.directory,isDirectory:true)
        let parameters = SSHParameters(profile:plan.profile,key:URL(fileURLWithPath:plan.keyPath),
            socket:dir.appendingPathComponent("m"),hosts:dir.appendingPathComponent("host"))
        let fm=FileManager.default
        guard let a=try? fm.attributesOfItem(atPath:dir.path),
              a[.type] as? FileAttributeType == .typeDirectory,
              (a[.posixPermissions] as? NSNumber)?.intValue == 0o700,
              (a[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              let pin=try? String(contentsOf:parameters.hosts,encoding:.utf8),
              pin=="shell-gate "+plan.profile.hostKey+"\n", getppid()==parent else { return 1 }
        _ = fcntl(0,F_SETFD,FD_CLOEXEC)
        let ssh = Runner.process("/usr/bin/ssh",parameters.master)
        do { try ssh.run() } catch { return 1 }
        // A killed controller closes this descriptor. A frozen controller stops heartbeats.
        var last = ContinuousClock.now
        var clients = [UInt8:Int32]()
        while getppid() == parent, ssh.isRunning {
            var descriptor = pollfd(fd:0, events:Int16(POLLIN), revents:0)
            let ready = Darwin.poll(&descriptor,1,500)
            if ready < 0 && errno == EINTR { continue }
            if ready < 0 || last.duration(to:.now) >= .seconds(6) { break }
            if ready == 0 { continue }
            guard descriptor.revents == Int16(POLLIN) else { break }
            var b:UInt8 = 0
            var client:Int32 = -1
            guard sg_read_message(0,&b,&client)==1 else { break }
            if client >= 0 {
                guard b > 0, b <= 96, clients[b] == nil else { Darwin.close(client); break }
                clients[b] = client
            } else if b == 0 {
                last = .now
            } else if b > 128, let old=clients.removeValue(forKey:b & 127) {
                Darwin.close(old)
            } else { break }
        }
        for client in clients.values {
            Darwin.shutdown(client,SHUT_RDWR)
            Darwin.close(client)
        }
        if ssh.isRunning {
            ssh.terminate()
            let deadline=ContinuousClock.now + .milliseconds(600)
            while ssh.isRunning && ContinuousClock.now < deadline { usleep(20_000) }
            if ssh.isRunning { _ = Darwin.kill(ssh.processIdentifier,SIGKILL) }
        }
        ssh.waitUntilExit()
        // No recursive deletion. Only the two reserved leaf names in our private directory.
        if let now=try? fm.attributesOfItem(atPath:dir.path),
           let original=a[.systemFileNumber] as? NSNumber, original == now[.systemFileNumber] as? NSNumber {
            _ = unlink(parameters.socket.path)
            _ = unlink(parameters.hosts.path)
            _ = rmdir(dir.path)
        }
        return 0
    }
}
