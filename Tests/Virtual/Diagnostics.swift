import Foundation
import Darwin

@main struct DiagnosticTests {
    static func main() throws {
        var w=LaunchWatch()
        w.enter(.boot,at:0)
        precondition(w.timeout(at:135)==nil && w.timeout(at:299)==nil)
        precondition(w.timeout(at:300) == .noGuest)
        for step in Stage.allCases {
            w.enter(step, at:0)
            if let limit=step.limit {
                precondition(w.timeout(at:Double(limit)-0.1)==nil)
                w.enter(step, at:Double(limit)-1)
                precondition(w.timeout(at:Double(limit)) != nil, "Unbounded \(step)")
            } else {precondition(w.timeout(at:86_401)==nil)}
        }
        w.enter(.download, at:0)
        w.progress(3, at:80)
        w.progress(3, at:135)
        precondition(w.timeout(at:155)==nil)
        w.progress(1, at:161)
        precondition(w.timeout(at:205) == .downloadSlow)
        w.enter(.running,at:206)
        precondition(w.timeout(at:9000)==nil)
        w.enter(.download,at:9001)
        for i in 1...50 {w.progress(i,at:9001+Double(i*60))}
        precondition(w.timeout(at:12001) == .downloadSlow)
        precondition(LaunchWatch.spaceOK(bytes:13_000_000_000,fresh:true))
        precondition(!LaunchWatch.spaceOK(bytes:500_000_000,fresh:true))
        precondition(LaunchWatch.spaceOK(bytes:3_000_000_000,fresh:false))
        precondition(!LaunchWatch.spaceOK(bytes:250_000_000,fresh:false))
        print("PASS bounded stages, progress that stalls, hard cap, long-running desktop and free space")
        var decoder=BootDecoder()
        let dangerous="synthetic-person 192.0.2.111 sk-fake-secret /Users/alice"
        func feed(_ line:String)->[Milestone] {decoder.consume(Data(line.utf8))}
        precondition(feed(dangerous+"\nDISPLAY_OK "+dangerous+"\n").isEmpty)
        precondition(feed("FIR").isEmpty && feed("ST_BOOT\r\nROOM_BOOT\n")==[.seed,.service])
        precondition(feed("ROOM_BOOT\n").isEmpty)
        precondition(feed(String(repeating:"a",count:50000)+"ROOM_BOOT\nINSTALL_BASE\n")==[.packages])
        precondition(feed("[    0.0] Linux version 6.0 secret\n")==[.kernel])
        precondition(feed("Kernel panic - not syncing: \(dangerous)\n")==[.panic])
        print("PASS serial chunking, overflow, redaction and repeated markers")
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:root)}
        let dir=root.appendingPathComponent("Reports")
        let folder=ReportStore(dir)
        let latest=dir.appendingPathComponent("Latest.txt")
        let previous=dir.appendingPathComponent("Previous.txt")
        let failure=dir.appendingPathComponent("LastFailure.txt")
        let d=StartupLog(store:folder)
        d.move(.boot)
        d.mark(.kernel)
        for _ in 0..<200 {d.mark(.packages)}
        d.fail(.noGuest)
        let report=try String(contentsOf:failure,encoding:.utf8)
        precondition(report.contains(Problem.noGuest.rawValue) && report.contains("0.9.0"))
        precondition(report.utf8.count<16_384 && !report.contains("/Users/") && !report.contains("secret") && !report.contains("192.0.2.111"))
        let before=try Data(contentsOf:latest)
        precondition(!before.isEmpty)
        let next=StartupLog(store:ReportStore(dir))
        next.move(.running)
        let prior=try Data(contentsOf:previous)
        let retained=try String(contentsOf:failure,encoding:.utf8)
        precondition(prior==before && retained==report)
        for f in [latest,previous,failure] {
            let attr=try fm.attributesOfItem(atPath:f.path)
            precondition((attr[.posixPermissions] as? NSNumber)?.intValue==0o600)
        }
        let trap=root.appendingPathComponent("sentinel")
        try "protected".write(to:trap,atomically:true,encoding:.utf8)
        let linked=root.appendingPathComponent("link")
        try fm.createSymbolicLink(at:linked,withDestinationURL:dir)
        precondition(!ReportStore(linked).available)
        try fm.removeItem(at:latest)
        try fm.createSymbolicLink(at:latest,withDestinationURL:trap)
        next.move(.verify)
        let unchanged=try String(contentsOf:trap,encoding:.utf8)
        precondition(unchanged=="protected")
        print("PASS private bounded reports, previous and last failure survive, links safe")
    }
}
