import Testing
import Foundation
@testable import GateCore

@Suite("Допуск к рабочему каналу")
struct GateTests {
    @Test("Профиль устройства доступен только владельцу, ссылки отклоняются")
    func profileStorage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Shell Gate " + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pairing = Pairing(directory: folder)
        _ = try pairing.makeKey()
        let profile = HostProfile(address:"192.0.2.31", port:22, user:"tester", hostKey:template)
        let config = folder.appendingPathComponent("profile.json")
        try pairing.save(profile)
        #expect(try pairing.load() == profile)
        let mode = try FileManager.default.attributesOfItem(atPath: config.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        try FileManager.default.setAttributes([.posixPermissions:0o644],ofItemAtPath:pairing.key.path)
        #expect(!pairing.configured)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:pairing.key.path)
        #expect(pairing.configured)
        let other = folder.appendingPathComponent("other")
        try FileManager.default.moveItem(at:config,to:other)
        try FileManager.default.createSymbolicLink(at:config,withDestinationURL:other)
        #expect(!pairing.configured)
        try FileManager.default.removeItem(at:config)
        try FileManager.default.moveItem(at:other,to:config)
        try FileManager.default.setAttributes([.posixPermissions:0o666],ofItemAtPath:config.path)
        #expect(!pairing.configured)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:config.path)
        #expect(pairing.configured)
    }
    let template = "ssh-ed25519 " + Data([0,0,0,11] + Array("ssh-ed25519".utf8) + [0,0,0,32] + Array(repeating: 0x53, count: 32)).base64EncodedString()
    @Test("X · Принимаем только строгий формат узла и имени")
    func profile() throws {
        let example = HostProfile(address: "192.0.2.15", port: 22, user: "mac-test", hostKey: template)
        #expect(example.valid)
        let decoded = try HostProfile.read(JSONEncoder().encode(example))
        #expect(decoded == example)
        for address in ["host", "-R", "::1", "0.0.0.0", "1.2.3.256", "1.2.3.4\n"] {
            #expect(!HostProfile(address: address, port: 22, user: "guest", hostKey: template).valid)
        }
        for name in ["root", "me@host", "-i", "", "user name", "u\rname", "u/xx"] {
            #expect(!HostProfile(address: "192.0.2.5", port: 22, user: name, hostKey: template).valid)
        }
        for key in ["", template + "\nextra", "ssh-ed25519 abc", template + " edit"] {
            #expect(!HostProfile(address: "192.0.2.5", port: 22, user: "u", hostKey: key).valid)
        }
        for port in [0, -1, 65536] {
            #expect(!HostProfile(address: "192.0.2.5", port: port, user: "u", hostKey: template).valid)
        }
        #expect(throws: (any Error).self) { try HostProfile.read(Data("{}".utf8)) }
        let extra = Data(#"{"command":"echo","port":22,"address":"192.0.2.1","user":"u","hostKey":"\#(template)"}"#.utf8)
        #expect(throws: (any Error).self) { try HostProfile.read(extra) }
    }

    @Test("X · Точный адрес HTTPS и одна согласованная строка Host")
    func parse() {
        func target(_ dest: String, _ host: String? = nil, _ extra: String = "") -> String? {
            let raw = "CONNECT \(dest) HTTP/1.1\r\nHost: \(host ?? dest)\r\n\(extra)\r\n"
            return ConnectRequest.parse(Data(raw.utf8))
        }
        #expect(target("api.example.com:443") == "api.example.com")
        #expect(target("API.Example.Com:443", "api.example.com:443","Proxy-Connection: keep-alive\r\n") == "api.example.com")
        for bad in ["x", "example.com:80", "example.com", "example.com:443:443", "x.test:444",
                    "127.0.0.1:443", "[::1]:443", "local:443", "a.local:443", "x.localhost:443",
                    "a@b.com:443", "-o.example:443", "x.example/:443", "x.example\u{0}:443", "a..b:443"] {
            #expect(target(bad) == nil)
        }
        #expect(target("one.com:443","two.com:443") == nil)
        for header in ["Host: two.com:443\r\n","Content-Length: 5\r\n","Transfer-Encoding: chunked\r\n", " not-a-header\r\n"] {
            #expect(target("one.com:443",nil,header) == nil)
        }
        #expect(ConnectRequest.parse(Data("POST / HTTP/1.1\r\n\r\n".utf8)) == nil)
        #expect(ConnectRequest.parse(Data(repeating: 66, count: 17000)) == nil)
    }

    @Test("Y · Поколения допуска не пересекаются, позднее подтверждение ничего не открывает")
    func epochs() {
        let access = LaunchState()
        #expect(!access.open)
        let old = access.begin()
        #expect(access.confirm(old, proof: .all))
        #expect(access.open)
        access.revoke()
        #expect(!access.open)
        let fresh = access.begin()
        #expect(!access.confirm(old, proof: .all))
        #expect(!access.open)
        #expect(access.confirm(fresh, proof: .all))
        #expect(access.open)
        access.revoke()
        #expect(!access.confirm(fresh, proof: .all))
    }

    @Test("Z · Ни один пропуск проверки не разрешает запуск", arguments: 0..<32)
    func noBypass(_ bits: Int) {
        let state = LaunchState()
        let ticket = state.begin()
        #expect(state.confirm(ticket, proof: Proof(rawValue: bits)) == (bits == 15))
        #expect(state.open == (bits == 15))
        #expect(!state.confirm(ticket, proof: .all))
    }

    @Test("X · У подключения нет запасного маршрута при пропаже управляющего сокета")
    func commands() {
        let temp = URL(fileURLWithPath: "/tmp/no-real-key")
        let conf = SSHParameters(profile: HostProfile(address: "192.0.2.1", port: 22, user: "user", hostKey: template),
                                 key: temp, socket: temp, hosts: temp)
        let master = conf.master
        for arg in ["-N", "-M", "StrictHostKeyChecking=yes", "PasswordAuthentication=no", "IdentitiesOnly=yes",
                    "IdentityAgent=none", "BatchMode=yes", "ForwardAgent=no", "UserKnownHostsFile=/tmp/no-real-key"] {
            #expect(master.contains(arg))
        }
        let fwd = conf.forward("example.com", port: 443)
        #expect(fwd.contains("ProxyCommand=/usr/bin/false"))
        #expect(fwd.contains("example.com:443"))
        #expect(!fwd.contains("-i"))
    }

    @Test("Z · Чужие имена, похожие на разрешённые, отклоняются")
    func hostBoundaries() {
        for name in ["claude.ai","api.anthropic.com","a.claude.ai","assets.claude.app","platform.claude.com"] {
            #expect(ClientPolicy.permits(name))
        }
        for name in ["notclaude.ai","api.anthropic.com.local","claude.com.example.test","internal",""] {
            #expect(!ClientPolicy.permits(name))
        }
    }

    @Test("Z · При переподключении не запускаем второй экземпляр")
    func existingProcess() {
        #expect(ClientPolicy.decision(ownAlive: false, otherAlive: false, signed: true) == .launch)
        #expect(ClientPolicy.decision(ownAlive: true, otherAlive: false, signed: true) == .resume)
        #expect(ClientPolicy.decision(ownAlive: true, otherAlive: true, signed: true) == .refuse)
        #expect(ClientPolicy.decision(ownAlive: false, otherAlive: true, signed: true) == .refuse)
        #expect(ClientPolicy.decision(ownAlive: false, otherAlive: false, signed: false) == .refuse)
    }

    @Test("Z · Локальное сопряжение сохраняет прежний ключ и профиль")
    func pairing() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let local = Pairing(directory:root)
        #expect(!local.configured)
        let key = try local.makeKey()
        #expect(key.hasPrefix("ssh-ed25519 "))
        #expect(try local.makeKey() == key)
        #expect(!local.configured)
        let conf = HostProfile(address:"192.0.2.5",port:22,user:"member",hostKey:template)
        try local.save(conf)
        #expect(try local.load() == conf)
        #expect(local.configured)
        let mode = try FileManager.default.attributesOfItem(atPath:local.key.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
    }
    @Test("Z · Единственное следующее действие для первого запуска и выхода")
    func firstAction() {
        #expect(ClientPolicy.pairAction(hasKey:false) == .copy)
        #expect(ClientPolicy.pairAction(hasKey:true) == .pick)
        #expect(ClientPolicy.finished(wasOnline:true, success:true))
        #expect(!ClientPolicy.finished(wasOnline:false, success:true))
        #expect(!ClientPolicy.finished(wasOnline:true, success:false))
    }
}
