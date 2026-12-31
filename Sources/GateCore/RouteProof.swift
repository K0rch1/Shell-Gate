import Darwin
import Foundation

/// An independent HTTPS endpoint sees the egress of the pinned server.
/// It is not evidence of the person's location or the provider's assessment.
enum RouteProof {
    struct Echo: Decodable { let ip, country: String }
    static let endpoint = "api.country.is"
    static func ipv6(_ input:String) -> Data? {
        let text = input.lowercased()
        guard text.utf8.count <= 45, text.utf8.allSatisfy({
            (48...57).contains($0) || (97...102).contains($0) || $0 == 58
        }) else { return nil }
        var address=in6_addr()
        guard inet_pton(AF_INET6,text,&address)==1 else { return nil }
        let bytes = withUnsafeBytes(of:&address) { Data($0) }
        // Global unicast only. No mapped IPv4, scopes, multicast or local links.
        return bytes[0] & 0xe0 == 0x20 ? bytes : nil
    }
    static func accepts(_ body:Data,profile:HostProfile) -> Bool {
        guard profile.valid, body.count <= 1024,
              let record=try? JSONDecoder().decode(Echo.self,from:body),
              record.country == "DE" else { return false }
        if record.ip == profile.address { return true }
        guard let six=profile.exitIPv6, let expected=ipv6(six), let seen=ipv6(record.ip) else { return false }
        return expected == seen
    }
}

/// A delayed result cannot revive a revoked or expired permission.
final class RouteLease: @unchecked Sendable {
    private let lock=NSLock()
    private var session:UUID?
    private var deadline:ContinuousClock.Instant?
    func reset(_ id:UUID) { lock.withLock { session=id; deadline=nil } }
    func cancel() { lock.withLock { session=nil; deadline=nil } }
    func confirm(_ id:UUID,at time:ContinuousClock.Instant = .now) -> Bool {
        lock.withLock {
            guard session==id else { return false }
            if let deadline, time >= deadline { return false }
            deadline=time + .seconds(60)
            return true
        }
    }
    func fresh(_ id:UUID,at time:ContinuousClock.Instant = .now) -> Bool {
        lock.withLock { session==id && deadline.map { time < $0 } == true }
    }
}
