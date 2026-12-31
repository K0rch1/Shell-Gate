import Foundation
import Darwin

public enum GateError: String, LocalizedError {
    case invalid = "Проверьте файл подключения."
    case unavailable = "Не удалось открыть локальный канал."
    case lost = "Подключение прервалось. Повторите проверку."
    case key = "Не удалось подготовить ключ на этом Mac."
    case host = "Нет связи с узлом. Проверьте доступ и ключ сервера."
    case forward = "Узел не подтвердил передачу HTTPS. Проверьте доступ."
    case route = "Не подтверждены адрес сервера и выход в Германии. Соединение закрыто."
    case isolation = "macOS не подтвердила изоляцию. Запуск отменён."
    case client = "Нужна подписанная версия Claude Code. Проверьте установку или перезапустите Shell Gate после обновления."
    case project = "Папка проекта недоступна. В меню «…» выберите другую папку."
    case signIn = "Вход не завершён. Откройте Code и при необходимости выберите «Войти…»."
    case running = "Сначала завершите уже открытый Claude через ⌘Q."
    case stopped = "Клиент завершил работу. Канал закрыт."
    case noReply = "В течение 45 секунд не получены данные клиента. Канал закрыт."
    case changed = "Сеть изменилась. Повторите проверку."
    case asleep = "После сна нужна новая проверка."
    public var errorDescription: String? { rawValue }
}

public struct HostProfile: Codable, Equatable, Sendable {
    public let address: String, port: Int, user: String, hostKey: String
    public let exitIPv6: String?
    public init(address: String, port: Int, user: String, hostKey: String, exitIPv6:String? = nil) {
        self.address = address
        self.exitIPv6 = exitIPv6
        self.port = port
        self.user = user
        self.hostKey = hostKey
    }
    public var valid: Bool {
        if let exitIPv6, RouteProof.ipv6(exitIPv6) == nil { return false }
        var v4 = in_addr()
        let prefix: [UInt8] = [0,0,0,11] + Array("ssh-ed25519".utf8) + [0,0,0,32]
        guard address.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }),
              inet_pton(AF_INET, address, &v4) == 1, address != "0.0.0.0",
              (1...65535).contains(port), user != "root",
              user.range(of: #"\A[a-z_][a-z0-9_-]{0,30}\z"#, options: .regularExpression) != nil,
              hostKey.hasPrefix("ssh-ed25519 "),
              let blob = Data(base64Encoded: String(hostKey.dropFirst(12))),
              blob.count == 51, blob.starts(with: prefix) else { return false }
        return true
    }
    public static func read(_ data: Data) throws -> Self {
        guard data.count <= 4096, let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(map.keys) == ["address","port","user","hostKey"] ||
              (Set(map.keys) == ["address","port","user","hostKey","exitIPv6"] && map["exitIPv6"] is String),
              let result = try? JSONDecoder().decode(Self.self, from: data), result.valid else { throw GateError.invalid }
        return result
    }
}

public enum ConnectRequest {
    public static func parse(_ value: Data) -> String? {
        guard value.count <= 16384, let raw = String(data: value, encoding: .ascii), raw.hasSuffix("\r\n\r\n") else { return nil }
        let lines = String(decoding: value.dropLast(4), as: UTF8.self).components(separatedBy: "\r\n")
        let parts = lines[0].components(separatedBy: " ")
        guard parts.count == 3, parts[0] == "CONNECT", parts[2] == "HTTP/1.1" else { return nil }
        let authority = parts[1].lowercased()
        guard authority.hasSuffix(":443") else { return nil }
        let name = String(authority.dropLast(4))
        let labels = name.components(separatedBy: ".")
        guard name.count <= 253, labels.count > 1, let last = labels.last,
              last.utf8.allSatisfy({ (97...122).contains($0) }),
              !["local","localhost","internal","home","arpa","lan"].contains(last),
              labels.allSatisfy({ word in
                  (1...63).contains(word.count) && word.first != "-" && word.last != "-" &&
                  word.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
              }) else { return nil }
        var found = false
        for line in lines.dropFirst() {
            guard line.utf8.allSatisfy({(32...126).contains($0)}), let colon = line.firstIndex(of: ":") else { return nil }
            let key = line[..<colon].lowercased()
            guard !key.isEmpty, key.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }) else { return nil }
            if key == "content-length" || key == "transfer-encoding" { return nil }
            if key == "host" {
                let actual = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
                guard !found, actual == authority else { return nil }
                found = true
            }
        }
        return found ? name : nil
    }
}

public struct Proof: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let isolated = Self(rawValue: 1)
    public static let pinned = Self(rawValue: 2)
    public static let verified = Self(rawValue: 4)
    public static let client = Self(rawValue: 8)
    public static let all: Self = [.isolated, .pinned, .verified, .client]
}

public final class LaunchState: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: UUID?
    private var allowed = false
    public init() {}
    public var open: Bool { lock.withLock { allowed } }
    public func begin() -> UUID {
        lock.withLock {
            allowed = false
            let next = UUID()
            pending = next
            return next
        }
    }
    public func confirm(_ id: UUID, proof: Proof) -> Bool {
        lock.withLock {
            guard id == pending else { return false }
            pending = nil
            allowed = proof == .all
            return allowed
        }
    }
    public func revoke() { lock.withLock { allowed = false; pending = nil } }
}

struct SSHParameters: Sendable {
    let profile: HostProfile
    let key: URL, socket: URL, hosts: URL
    private var common: [String] {
        ["-F","/dev/null","-S",socket.path, "-T","-p",String(profile.port), "-l",profile.user,
         "-o","BatchMode=yes","-o","IdentityAgent=none","-o","ForwardAgent=no",
         "-o","PasswordAuthentication=no","-o","KbdInteractiveAuthentication=no",
         "-o","StrictHostKeyChecking=yes","-o","UpdateHostKeys=no","-o","GlobalKnownHostsFile=/dev/null",
         "-o","HostKeyAlias=shell-gate","-o","UserKnownHostsFile=" + hosts.path,
         "-o","HostKeyAlgorithms=ssh-ed25519","-o","ConnectionAttempts=1","-o","ConnectTimeout=8"]
    }
    var master: [String] {
        common + ["-N","-M","-i",key.path,"-o","IdentitiesOnly=yes","-o","ServerAliveInterval=3",
                  "-o","ServerAliveCountMax=2","-o","ControlPersist=no","-o","ExitOnForwardFailure=yes",profile.address]
    }
    private var viaMaster: [String] {
        common + ["-o","ProxyCommand=/usr/bin/false","-o","ControlMaster=no","-o","PubkeyAuthentication=no"]
    }
    var check: [String] { viaMaster + ["-O","check",profile.address] }
    func forward(_ host: String, port: Int) -> [String] {
        viaMaster + ["-W","\(host):\(port)",profile.address]
    }
}
