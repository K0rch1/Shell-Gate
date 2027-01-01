import Foundation
import Darwin

@main struct PanicChecks {
    static func main() throws {
        let secret="private-value /Users/lab 192.0.2.3 0xffff0000"
        let heading="Kernel panic - not syncing: "
        func feed(_ line:String)->[Milestone] {
            var decoder=BootDecoder()
            return decoder.consume(Data((line+"\r\n").utf8))
        }
        func check(_ ok:Bool,_ label:String) {
            if !ok {print("FAIL \(label)");exit(1)}
        }
        check(feed("install: example "+heading+secret).isEmpty,"ordinary echo mistaken for V03")
        check(feed("[ 1.5] EXT4-fs (vda1): mounted filesystem").first == .rootDisk,"healthy mount")
        check(feed("documentation: EXT4-fs error (device vda1): example").isEmpty,"ordinary echo mistaken for disk error")
        for text in ["EXT4-fs error (device vda1): bad checksum","EXT4-fs (vda1): Remounting filesystem read-only","Aborting journal on device vda1-8.","VFS: Unable to mount root fs on unknown-block(0,0)"] {
            check(feed("[ 10.1] "+text)==[.diskError],"missing disk error")
        }
        check(feed("SG_VERIFIED")==[.verified],"package hashes")
        check(feed("Out of memory: Killed process 42").isEmpty,"process exit alone is not V03")
        let cases:[(String,Milestone)]=[
            ("Out of memory: compulsory panic_on_oom is enabled",.panicMemory),
            ("System is deadlocked on memory",.panicMemory),
            ("EXT4-fs (device vda1): panic forced after error",.panicExt4),
            ("Attempted to kill init! exitcode=0x0000000b",.panicInit),
            ("VFS: Unable to mount root fs on unknown-block(0,0)",.panicRoot),
            ("Asynchronous SError Interrupt",.panicSError),
            ("Oops: Fatal exception in interrupt",.panicException),
            ("Fatal exception",.panicException),
            ("softlockup: hung tasks",.panicLockup),
            ("unclassified issue",.panic)
        ]
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? FileManager.default.removeItem(at:tmp)}
        for (i,entry) in cases.enumerated() {
            let (reason,expected)=entry
            var decoder=BootDecoder()
            let line="[   13.005401] "+heading+reason+" "+secret+"\r\n"
            let end="[   13.300001] ---[ end "+heading+reason+" ]---\n"
            let out=(line+end).utf8.flatMap {decoder.consume(Data([$0]))}
            check(out == [expected] && expected.isPanic,"case \(i) deduplication and category")
            check(feed(end)==[expected],"case \(i) end marker")
            check(decoder.consume(Data((heading+"second reason\n"+heading+"Out of memory\n").utf8)).isEmpty,"first panic wins across chunks")
            let root=tmp.appendingPathComponent("test\(i)")
            let log=StartupLog(store:ReportStore(root))
            log.move(.packages)
            log.mark(.verified)
            log.mark(expected)
            log.fail(.panic)
            log.fail(.shutdown)
            let saved=try String(contentsOf:root.appendingPathComponent("LastFailure.txt"),encoding:.utf8)
            check(saved.contains("V03") && saved.contains("V05") && saved.contains(expected.rawValue),"both events")
            check(saved.contains("До V03") && saved.contains(Milestone.verified.rawValue),"last successful milestone")
            check(!saved.contains("private-value") && !saved.contains("0xffff") && !saved.contains("192.0.2") && !saved.contains("/Users/"),"no console data")
            log.newAttempt()
            check(!log.text().contains("До V03"),"previous attempt is not current")
        }
        let log=StartupLog(store:ReportStore(tmp.appendingPathComponent("fault")))
        log.move(.packages)
        log.mark(.diskError)
        guard let fault=Problem(rawValue:"D06") else {print("FAIL D06 missing");exit(2)}
        log.fail(fault)
        log.fail(.shutdown)
        check(log.text().contains("До V05   D06") && log.text().contains("V05   "), "previous failure shown next to V05")
        log.newAttempt()
        check(!log.text().contains("До V05   D06"),"no stale cause")
        var disk=BootDecoder()
        let fixture="SG_VERIFIED\n[ 13.1] EXT4-fs error (device vda1): "+secret+"\n[ 13.2] "+heading+"EXT4-fs (device vda1): panic forced after error\n"
        check(disk.consume(Data(fixture.utf8)) == [.verified,.diskError,.panicExt4],"filesystem error before panic")
        check(!Milestone.verified.isPanic && !Milestone.diskError.isPanic,"successful and separate events")
        print("PASS V03 classifications, fallback, split lines, duplicate footer, V05, redaction and new attempt")
    }
}
