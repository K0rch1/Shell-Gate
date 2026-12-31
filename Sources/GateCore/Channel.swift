import Foundation
import Darwin

/// One listener stays reserved for the entire life of the supervised process.
/// All approvals refer to a unique attempt. A late worker cannot reopen a gate.
public final class Channel: @unchecked Sendable {
    private let gate = LaunchState()
    private let lock = NSLock()
    private var active: UUID?
    private var link: SSHTunnel?
    private var renewal:Task<Void,Never>?
    private let lease = RouteLease()
    private let requireUI:Bool
    private var failure:(@Sendable (GateError) -> Void)?
    public let bridge: LoopbackBridge
    public init(requireUI:Bool=false) throws {
        self.requireUI = requireUI
        bridge = try LoopbackBridge()
    }

    public func begin() -> UUID {
        lock.withLock {
            clearLocked()
            let id = gate.begin()
            lease.reset(id)
            active = id
            return id
        }
    }

    public func attach(_ id: UUID, profile: HostProfile, key: URL,
                       loss: @escaping @Sendable (GateError) -> Void) throws {
        let tunnel = try SSHTunnel(profile: profile, key: key) { [weak self] in
            guard let self, self.revoke(id) else { return }
            loss(.lost)
        }
        try lock.withLock {
            guard active == id, link == nil else { throw GateError.lost }
            link = tunnel
            failure = loss
        }
        try tunnel.start(requireUI:requireUI)
    }

    public func checkHTTPS(_ id: UUID, policy: String) throws {
        guard let tunnel = lock.withLock({ active == id ? link : nil }), tunnel.connected else { throw GateError.lost }
        // A pending check must not reopen an existing client. Use a fresh listener.
        let test = try LoopbackBridge()
        defer { test.shutdown() }
        test.enable { name in
            guard name == RouteProof.endpoint else { throw GateError.invalid }
            return try tunnel.stream(host: name, port: 443)
        }
        let args = PortGuard.arguments(port: test.port, policy: policy, tool: URL(fileURLWithPath:"/usr/bin/curl"),
            args: ["-q","--silent","--fail","--max-time","9","--proxy","http://127.0.0.1:\(test.port)",
                   "--proto","=https","--max-filesize","1024","--write-out","\n%{http_code}",
                   "https://\(RouteProof.endpoint)/"])
        guard let body=Runner.checkedBody(args), test.hasResponse,
              RouteProof.accepts(body,profile:tunnel.profile),tunnel.connected else { throw GateError.route }
        try lock.withLock {
            guard active==id, link===tunnel, lease.confirm(id) else { throw GateError.lost }
            tunnel.renew()
            if renewal == nil {
                renewal=Task.detached(priority:.utility) { [weak self] in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for:.seconds(40)) } catch { return }
                        guard let self,!Task.isCancelled else { return }
                        do { try self.checkHTTPS(id,policy:policy) }
                        catch {
                            let callback=self.lock.withLock { self.active==id ? self.failure : nil }
                            if self.revoke(id) { callback?(.route) }
                            return
                        }
                    }
                }
            }
        }
    }

    public func authorize(_ id: UUID, proof: Proof) throws {
        try lock.withLock {
            guard active == id, let tunnel = link, tunnel.connected, lease.fresh(id),
                  gate.confirm(id, proof: proof) else { throw GateError.lost }
            bridge.enable { [weak gate,weak lease] name in
                guard gate?.open == true,lease?.fresh(id) == true, ClientPolicy.permits(name) else { throw GateError.invalid }
                return try tunnel.stream(host: name, port: 443)
            }
        }
    }
    public var available: Bool {
        lock.withLock { active.map { lease.fresh($0) } == true && gate.open && link?.connected == true }
    }

    private func clearLocked() {
        renewal?.cancel()
        renewal=nil
        lease.cancel()
        failure=nil
        active = nil
        gate.revoke()
        bridge.revoke()
        link?.stop()
        link = nil
    }
    @discardableResult public func revoke(_ only: UUID? = nil) -> Bool {
        lock.withLock {
            guard only == nil || active == only else { return false }
            clearLocked()
            return true
        }
    }
    deinit { revoke(); bridge.shutdown() }
}

/// Local pairing. The application never reads private key material.
public struct Pairing: Sendable {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }
    public var key: URL { directory.appendingPathComponent("device") }
    private var publicKey: URL { directory.appendingPathComponent("device.pub") }
    private var config: URL {
        let germany=directory.appendingPathComponent("profile-de.json")
        if (try? FileManager.default.attributesOfItem(atPath:germany.path)) != nil { return germany }
        return directory.appendingPathComponent("profile.json")
    }
    public var configured: Bool { (try? load()) != nil }
    private func safe(_ url: URL, folder: Bool = false, allowPublic: Bool = false) -> Bool {
        guard let a = try? FileManager.default.attributesOfItem(atPath:url.path),
              a[.type] as? FileAttributeType == (folder ? .typeDirectory : .typeRegular),
              (a[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              let mode = (a[.posixPermissions] as? NSNumber)?.intValue else { return false }
        return (mode & (allowPublic ? 0o022 : 0o077)) == 0
    }
    public func load() throws -> HostProfile {
        guard safe(directory,folder:true), safe(key), FileManager.default.isReadableFile(atPath: key.path)
            else { throw GateError.key }
        guard safe(config), let data = try? Data(contentsOf: config) else { throw GateError.invalid }
        return try HostProfile.read(data)
    }
    public func makeKey() throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        guard safe(directory,folder:true) else { throw GateError.key }
        if !FileManager.default.fileExists(atPath: key.path) {
            guard (try? FileManager.default.attributesOfItem(atPath:key.path)) == nil,
                  (try? FileManager.default.attributesOfItem(atPath:publicKey.path)) == nil else { throw GateError.key }
            guard Runner.bounded("/usr/bin/ssh-keygen", ["-q","-t","ed25519","-N","","-C","shell-gate","-f",key.path])
            else { throw GateError.key }
        }
        guard safe(key), safe(publicKey,allowPublic:true),
              let text = try? String(contentsOf: publicKey, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              text.hasPrefix("ssh-ed25519 "), !text.contains("\n") else { throw GateError.key }
        return text
    }
    public func save(_ profile: HostProfile) throws {
        guard profile.valid, safe(directory,folder:true), safe(key) else { throw GateError.invalid }
        let tmp = directory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:tmp) }
        try JSONEncoder().encode(profile).write(to: tmp, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:tmp.path)
        guard safe(tmp), Darwin.rename(tmp.path, config.path) == 0 else { throw GateError.invalid }
    }
}
