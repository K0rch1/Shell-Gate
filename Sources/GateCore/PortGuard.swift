import Darwin
import Foundation

public enum PortGuard {
    public static func arguments(port: UInt16, policy: String, tool: URL, args: [String]) -> [String] {
        ["-D", "PORT=\(port)", "-p", policy, tool.path] + args
    }
    public static func verify(program: URL, port: UInt16, policy: String) -> Bool {
        guard port > 1024, !policy.isEmpty else { return false }
        return Runner.bounded("/usr/bin/sandbox-exec",
            arguments(port: port, policy: policy, tool: program, args: ["--probe","\(port)"]))
    }
    public static func probe(port: UInt16) -> Bool {
        guard let allowed = try? LocalSocket.connect(port) else { return false }
        Darwin.close(allowed)
        for family in [AF_INET, AF_INET6] {
            for kind in [SOCK_STREAM, SOCK_DGRAM] {
                let fd = socket(family, kind, 0)
                guard fd >= 0 else { return false }
                defer { Darwin.close(fd) }
                var v4 = LocalSocket.address(1)
                var v6 = sockaddr_in6()
                v6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
                v6.sin6_family = sa_family_t(AF_INET6)
                v6.sin6_addr = in6addr_loopback
                v6.sin6_port = UInt16(1).bigEndian
                func tryAddress<T>(_ address: inout T) -> Bool {
                    withUnsafePointer(to: &address) { ptr in
                        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
                            var sample: UInt8 = 1
                            let size = socklen_t(MemoryLayout<T>.size)
                            let failed = kind == SOCK_STREAM
                                ? Darwin.connect(fd, addr, size) == -1
                                : Darwin.sendto(fd, &sample, 1, 0, addr, size) == -1
                            return failed && (errno == EPERM || errno == EACCES)
                        }
                    }
                }
                if !(family == AF_INET ? tryAddress(&v4) : tryAddress(&v6)) { return false }
            }
        }
        return true
    }
}
