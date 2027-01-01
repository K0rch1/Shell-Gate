import Foundation
import Darwin
@main struct DiskTest {
    static func main() throws {
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir=tmp.appendingPathComponent("user")
        try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:tmp)}
        try Workspace.prepare(dir)
        let lock=try Workspace.lock(dir)
        defer{close(lock)}
        do {_ = try Workspace.lock(dir);fatalError("concurrent access")} catch RoomError.busy {}
        let d=dir.appendingPathComponent("disk.raw")
        try Data("saved".utf8).write(to:d)
        do {_ = try Workspace.existing(dir);fatalError("short disk")} catch RoomError.installation {}
        let file=try FileHandle(forWritingTo:d)
        try file.truncate(atOffset:Workspace.size)
        try file.close()
        precondition(tryExists(dir))
        let read=try FileHandle(forReadingFrom:d)
        let prefix=try read.read(upToCount:5)
        precondition(prefix==Data("saved".utf8))
        try read.close()
        let next=Workspace.current(tmp)
        precondition(next.lastPathComponent=="ShellGateVM-092" && next != tmp.appendingPathComponent("ShellGateVM"))
        try Workspace.prepare(next)
        precondition(!tryExists(next))
        try Workspace.flagDisk(dir)
        do {_ = try Workspace.existing(dir);fatalError("flagged disk accepted")} catch RoomError.filesystem {}
        let flag=dir.appendingPathComponent("disk.fault")
        try FileManager.default.removeItem(at:flag)
        try FileManager.default.createSymbolicLink(at:flag,withDestinationURL:tmp.appendingPathComponent("missing"))
        do {_ = try Workspace.existing(dir);fatalError("flag symlink accepted")} catch RoomError.filesystem {}
        try FileManager.default.removeItem(at:flag)
        precondition(tryExists(dir))
        print("PASS separate path, persistent hold and flag symlink refusal")
        try FileManager.default.removeItem(at:d)
        try FileManager.default.createSymbolicLink(at:d,withDestinationURL:tmp)
        do {_ = try Workspace.existing(dir);fatalError("symlink")} catch RoomError.installation {}
        print("PASS exclusive disk, persisted marker, damaged image and symlink")
    }
    static func tryExists(_ dir:URL)->Bool {(try? Workspace.existing(dir))==true}
}
