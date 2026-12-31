// Separate opt-in integration probe for a paired device. No account or changes to its settings.
// Only this test imports a disposable copy of the rules. Removing that copy makes the next
// isolated HTTPS probe fail to start. The production policy and the server are never changed.
import Foundation
import Darwin
import GateCore

func record(_ passed: Bool, _ title:String) throws {
    guard passed else { print("FAIL " + title); throw GateError.lost }
    print("PASS " + title)
    fflush(stdout)
}
func test() throws {
    guard ProcessInfo.processInfo.environment["SHELL_GATE_TEST_DEVICE"] == "1",
          CommandLine.arguments.count == 2 else { throw GateError.invalid }
    let fm=FileManager.default
    let rules = try String(contentsOfFile:CommandLine.arguments[1],encoding:.utf8)
    let pair = Pairing(directory:fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("ShellGate",isDirectory:true))
    let profile=try pair.load()
    let scratch=URL(fileURLWithPath:"/private/tmp").appendingPathComponent("gate-probe-" + UUID().uuidString)
    try fm.createDirectory(at:scratch,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:scratch) }
    let extra=scratch.appendingPathComponent("probe.sb")
    try "(deny file-write* (literal \"/dev/null/unused-probe\"))\n".write(to:extra,atomically:true,encoding:.utf8)
    let policy=rules + "\n(import \"\(extra.path)\")\n"
    let session=try Channel()
    defer { session.revoke() }
    let id=session.begin()
    let fail=DispatchSemaphore(value:0)
    try session.attach(id,profile:profile,key:pair.key) { error in
        if error == .route { fail.signal() }
    }
    try record(!session.available,"no access with SSH alone")
    do {
        try session.authorize(id,proof:.all)
        throw GateError.isolation
    } catch GateError.lost {}
    try record(!session.available,"no access without a current response")
    try session.checkHTTPS(id,policy:policy)
    try session.authorize(id,proof:.all)
    try record(session.available,"admitted with the real pinned HTTPS route")
    let start=ContinuousClock.now
    while start.duration(to:.now) < .seconds(65) {
        if !session.available { throw GateError.lost }
        Thread.sleep(forTimeInterval:0.25)
    }
    try record(session.available,"still authorized beyond the initial 60 seconds after renewal")
    try fm.removeItem(at:extra)
    try record(fail.wait(timeout:.now()+35) == .success && !session.available,"failed repeat check revokes the route")
    do {
        try session.authorize(id,proof:.all)
        throw GateError.isolation
    } catch GateError.lost {}
    try record(!session.available,"stale attempt remains closed after failure")
    let new=session.begin()
    try session.attach(new,profile:profile,key:pair.key) { _ in }
    try session.checkHTTPS(new,policy:rules)
    try session.authorize(new,proof:.all)
    try record(session.available && session.revoke(new) && !session.available,"fresh independent check reconnects and can be revoked")
}
if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--watch-transport" { exit(GuardProcess.run()) }
do { try test() } catch { print("FAIL route test did not finish",error.localizedDescription);exit(1) }
