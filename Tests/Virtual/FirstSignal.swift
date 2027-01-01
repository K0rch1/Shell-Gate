import Foundation
import Virtualization
import Darwin

// Unpaired, offline test only. Disallow the user's disk and any real transport.
@main struct FirstSignal {
    static func main() throws {
        let dir=URL(fileURLWithPath:CommandLine.arguments[1])
        guard dir.lastPathComponent.hasPrefix("stand-") && ["release091","release092"].contains(dir.deletingLastPathComponent().lastPathComponent) else {exit(3)}
        let host=try Room(URL(fileURLWithPath:"Resources/PortGuard.sb"))
        host.wants=false
        let direct=CommandLine.arguments.contains("--direct")
        let waitReady=CommandLine.arguments.contains("--ready")
        let before=ProcessInfo.processInfo.systemUptime
        func now()->Int {Int(ProcessInfo.processInfo.systemUptime-before)}
        func line(_ text:String){print(now(),text);fflush(stdout)}
        var got=false,done=false
        var marks=Set<Milestone>()
        host.started={line("STARTED")}
        host.finished={done=true}
        host.marker={m in marks.insert(m);line(m.rawValue)}
        host.link.report={ [weak host] value in
            guard let host,!host.quit else{return}
            if value != host.phase {line(value)}
            host.report(value)
            precondition(!host.channel.available && !host.wants && host.pending==nil)
            if value.hasPrefix("ERROR") {host.stop()}
            if value=="READY" || (!waitReady && (value=="STARTING" || value=="PREPARING")) {
                got=true
                host.stop()
            }
        }
        let seed=URL(fileURLWithPath:CommandLine.arguments[2])
        let files=direct ? try LinuxFiles.checked(seed.deletingLastPathComponent()):nil
        try host.boot(dir,seed:seed,linux:files)
        if direct && !(host.machine != nil) {exit(2)}
        while !done && now() < (waitReady ? 750:190) {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.15))
            if !waitReady && now()>=150 && !host.quit {host.stop()}
        }
        guard host.diskFault==nil,!marks.contains(.diskError), !marks.contains(where:{$0.isPanic}),done,got,!host.channel.available else {line("FAIL missing status or shutdown");exit(4)}
        if direct && !marks.contains(.kernel) && !marks.contains(.initSystem) {
            line("FAIL no early Linux or systemd event")
            exit(5)
        }
        line("PASS first status and offline shutdown")
    }
}
