import Foundation
import Darwin

@main struct TestSecret {
    static func main() throws {
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Workspace.prepare(dir)
        defer{try? fm.removeItem(at:dir)}
        let other=dir.appendingPathComponent("new")
        try Workspace.prepare(other)
        let path=dir.appendingPathComponent("keyring.secret")
        let a=try BootSecret(directory:dir)
        let b=try BootSecret(directory:dir)
        let independent=try BootSecret(directory:other)
        let first=a.consume()
        precondition(first?.count==44 && first==b.consume())
        precondition(first != independent.consume() && a.consume()==nil)
        let attrs=try fm.attributesOfItem(atPath:path.path)
        precondition((attrs[.posixPermissions] as? NSNumber)?.intValue==0o600)
        try fm.setAttributes([.posixPermissions:0o644],ofItemAtPath:path.path)
        do { _=try BootSecret(directory:dir);fatalError("unprotected") }catch RoomError.blocked {}
        try fm.removeItem(at:path)
        try fm.createSymbolicLink(at:path,withDestinationURL:other.appendingPathComponent("keyring.secret"))
        do { _=try BootSecret(directory:dir);fatalError("symlink") }catch RoomError.blocked {}
        try fm.removeItem(at:path)
        try Data("test".utf8).write(to:path)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:path.path)
        do { _=try BootSecret(directory:dir);fatalError("truncated value") }catch RoomError.blocked {}
        print("PASS per-disk random key, single delivery, renewal, permissions, links and corruption")
    }
}
