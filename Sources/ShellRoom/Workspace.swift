import Foundation
import Darwin
import Security

/// A private, per-disk bootstrap password for the guest login keyring.
/// No account material, device keys or command-line arguments are used.
final class BootSecret: @unchecked Sendable {
    private let lock=NSLock()
    private var value:Data?
    init(directory:URL)throws {
        try Workspace.prepare(directory)
        let path=directory.appendingPathComponent("keyring.secret").path
        let fd=open(path,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0o600)
        if fd>=0 {
            var bytes=[UInt8](repeating:0,count:32)
            let made=SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes)==errSecSuccess
            let ok=made && Darwin.write(fd,bytes,bytes.count)==bytes.count && fsync(fd)==0
            close(fd)
            if !ok {unlink(path);throw RoomError.blocked}
        } else if errno != EEXIST {throw RoomError.blocked}
        let readFD=open(path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard readFD>=0 else {throw RoomError.blocked}
        defer {close(readFD)}
        var st=stat()
        var buf=[UInt8](repeating:0,count:33)
        guard fstat(readFD,&st)==0,st.st_nlink==1,(st.st_mode & S_IFMT)==S_IFREG,
              st.st_uid==getuid(),st.st_mode & 0o777 == 0o600,st.st_size==32,
              Darwin.read(readFD,&buf,buf.count)==32 else {throw RoomError.blocked}
        value=Data(buf.prefix(32)).base64EncodedData()
    }
    func consume()->Data? {
        lock.withLock {defer{value=nil};return value}
    }
}

enum Workspace {
    static let size:UInt64=10*1024*1024*1024
    static let fm=FileManager.default
    // A separate data directory, never an in-place upgrade of a suspect image.
    static func current(_ root:URL)->URL {root.appendingPathComponent("ShellGateVM-092")}
    static func flagDisk(_ dir:URL)throws {
        let fd=open(dir.appendingPathComponent("disk.fault").path,O_CREAT|O_WRONLY|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        if fd<0 {
            if errno == EEXIST {return}
            throw RoomError.installation
        }
        defer {close(fd)}
        guard fsync(fd)==0 else {throw RoomError.installation}
    }
    static func prepare(_ dir:URL) throws {
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let attrs=try fm.attributesOfItem(atPath:dir.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory,
              (attrs[.ownerAccountID] as? NSNumber)?.uint32Value==getuid(),
              let mode=attrs[.posixPermissions] as? NSNumber,mode.intValue & 0o077 == 0 else {throw RoomError.installation}
    }
    static func lock(_ dir:URL)throws -> Int32 {
        let fd=open(dir.appendingPathComponent("disk.lock").path,O_CREAT|O_RDWR|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard fd>=0 else{throw RoomError.installation}
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else{close(fd);throw RoomError.busy}
        return fd
    }
    static func existing(_ dir:URL)throws->Bool {
        let disk=dir.appendingPathComponent("disk.raw")
        var st=stat()
        guard lstat(dir.appendingPathComponent("disk.fault").path,&st) != 0,errno == ENOENT else {
            throw RoomError.filesystem
        }
        guard lstat(disk.path,&st)==0 else {
            if errno==ENOENT {return false}
            throw RoomError.installation
        }
        guard (st.st_mode & S_IFMT) == S_IFREG,st.st_uid==getuid(),st.st_nlink==1,st.st_size==Int64(size) else{throw RoomError.installation}
        return true
    }
    static func unpack(_ dir:URL,archive:URL)throws {
        if try existing(dir){return}
        let tmp=dir.appendingPathComponent(UUID().uuidString)
        try prepare(tmp)
        defer {try? fm.removeItem(at:tmp)}
        let proc=Process()
        proc.executableURL=URL(fileURLWithPath:"/usr/bin/tar")
        proc.arguments=["-xSf",archive.path,"-C",tmp.path,"disk.raw"]
        proc.standardOutput=FileHandle.nullDevice
        proc.standardError=FileHandle.nullDevice
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus==0 else{throw RoomError.installation}
        let file=tmp.appendingPathComponent("disk.raw")
        let handle=try FileHandle(forWritingTo:file)
        try handle.truncate(atOffset:size)
        try handle.synchronize()
        try handle.close()
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
        _=try existing(tmp)
        try fm.moveItem(at:file,to:dir.appendingPathComponent("disk.raw"))
    }
}
