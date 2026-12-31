import Foundation
import Darwin
import GateCore

enum LabError: Error { case failed(String) }
func require(_ ok: Bool, _ description: String) throws {
    if !ok { throw LabError.failed(description) }
    print("PASS " + description)
    fflush(stdout)
}
func readUntil(_ fd: Int32, _ suffix: String) -> Bool {
    var bytes: [UInt8] = []
    while bytes.count < 2048 {
        var b: UInt8 = 0
        guard Darwin.recv(fd, &b, 1, 0) == 1 else { return false }
        bytes.append(b)
        if bytes.suffix(suffix.utf8.count).elementsEqual(suffix.utf8) { return true }
    }
    return false
}
func request(_ port: UInt16) throws -> Int32 {
    let fd = try LocalSocket.connect(port)
    var timeout = timeval(tv_sec: 3, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    let query = "CONNECT probe.test:443 HTTP/1.1\r\nHost: probe.test:443\r\n\r\n"
    guard LocalSocket.write(fd, Data(query.utf8)) else { Darwin.close(fd); throw GateError.unavailable }
    return fd
}
func run() throws {
    let args = CommandLine.arguments
    let folder = URL(fileURLWithPath: args[1])
    let load = { (file: String) in try HostProfile.read(Data(contentsOf: folder.appendingPathComponent(file))) }
    let key = folder.appendingPathComponent("id")
    let profileText = try String(contentsOfFile: args[3], encoding: .utf8)
    let denied = try SSHTunnel(profile: load("different"), key: key)
    do { try denied.start(); denied.stop(); throw LabError.failed("accepted a different host key") }
    catch GateError.host { print("PASS rejects wrong host key") }
    let bridge = try LoopbackBridge()
    defer { bridge.shutdown() }
    let tunnel = try SSHTunnel(profile: load("profile"), key: key)
    defer { tunnel.stop() }
    let destination = Int(args[2])!
    let checker = URL(fileURLWithPath: args[0]).standardizedFileURL
    try require(PortGuard.verify(program: checker, port: bridge.port, policy: profileText), "runtime OS socket probe")
    let locked = try request(bridge.port)
    try require(!readUntil(locked, "200 Connection Established\r\n\r\n"), "closed before approval")
    Darwin.close(locked)
    try tunnel.start()
    let provider: LoopbackBridge.Provider = { name in
        guard name == "probe.test" else { throw GateError.invalid }
        return try tunnel.stream(host: "127.0.0.1", port: destination)
    }
    bridge.enable(provider)
    if args.last == "--controller" {
        print("READY \(bridge.port)")
        fflush(stdout)
        while readLine() != nil {}
        return
    }
    try require(!bridge.hasResponse, "an enabled listener is not a successful request")
    let curl = URL(fileURLWithPath: "/usr/bin/curl")
    func fetch(_ args: [String]) -> Bool {
        let command = PortGuard.arguments(port: bridge.port, policy: profileText, tool: curl,
                                          args: ["-q","--silent","--fail","--max-time","4"] + args)
        return Runner.bounded("/usr/bin/sandbox-exec", command)
    }
    let localURL = "http://127.0.0.1:\(destination)/sample"
    try require(Runner.bounded(curl.path, ["-q","--silent","--fail",localURL]), "unrestricted neighboring curl works")
    try require(!fetch([localURL]), "restricted curl cannot connect directly")
    let tunneled = ["--proxytunnel","--proxy","http://127.0.0.1:\(bridge.port)","http://probe.test:443/sample"]
    try require(fetch(tunneled), "isolated curl completes HTTP over the SSH connection")
    try require(bridge.hasResponse, "bidirectional data observed by the transport")
    let trusted = folder.appendingPathComponent("cert")
    let secure = ["--proxy","http://127.0.0.1:\(bridge.port)","https://probe.test/sample"]
    try require(!fetch(secure), "an untrusted certificate fails the HTTPS check")
    try require(fetch(["--cacert",trusted.path] + secure), "TLS over a restricted SSH connection")
    let client = try request(bridge.port)
    defer { Darwin.close(client) }
    try require(readUntil(client, "200 Connection Established\r\n\r\n"), "CONNECT accepted")
    try require(LocalSocket.write(client, Data("stream1".utf8)) && readUntil(client,"stream1"), "bidirectional echo")
    bridge.revoke()
    try require(!bridge.hasResponse, "no stale success after revocation")
    var byte: UInt8 = 0
    try require(Darwin.recv(client,&byte,1,0) == 0, "established flow ends at revocation")
    try require(!fetch(tunneled), "curl blocked after disconnect")
    let blocked = try request(bridge.port)
    try require(!readUntil(blocked, "200 Connection Established\r\n\r\n"), "new flow denied")
    Darwin.close(blocked)
    bridge.enable(provider)
    try require(fetch(tunneled), "isolated curl recovers after approval")
    let next = try request(bridge.port)
    defer { Darwin.close(next) }
    try require(readUntil(next,"200 Connection Established\r\n\r\n") && LocalSocket.write(next,Data("new".utf8)) &&
                readUntil(next,"new"), "fresh request works")
    try require(Darwin.recv(client,&byte,1,0) == 0, "old stream not revived")
    tunnel.stop()
    try require(Darwin.recv(next,&byte,1,0) == 0, "SSH loss terminates the second stream")
    var fallback = false
    do { let channel = try tunnel.stream(host: "127.0.0.1", port: destination); channel.close(); fallback = true } catch {}
    try require(!fallback, "stopped transport has no second route")
}
if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--watch-transport" { exit(GuardProcess.run()) }
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--probe" {
    exit(PortGuard.probe(port: UInt16(CommandLine.arguments[2])!) ? 0 : 1)
}
do { try run() } catch { print("FAIL \(error)"); exit(1) }
