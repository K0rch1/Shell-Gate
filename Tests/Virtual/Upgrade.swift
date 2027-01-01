import Foundation
import Darwin

// Cold boot a disposable disk without granting access to the server or using any profile.
@main struct Upgrade {
    static func main() throws {
        let args=CommandLine.arguments
        let dir=URL(fileURLWithPath:args[1])
        guard dir.lastPathComponent=="upgrade-lab" else {exit(4)}
        let lock=try Workspace.lock(dir)
        defer {close(lock)}
        let machine=try Room(URL(fileURLWithPath:"Resources/PortGuard.sb"))
        var finished=false,ready=false
        machine.wants=false
        machine.link.report={ [weak machine] msg in
            guard let machine, !machine.quit else{return}
            machine.report(msg)
            precondition(!machine.channel.available && machine.pending==nil)
            if msg=="READY" {
                ready=true
                print("PASS offline guest reached READY")
                fflush(stdout)
                machine.stop()
            } else if msg.hasPrefix("ERROR_") {machine.stop()}
        }
        machine.marker={print("stage",$0.rawValue);fflush(stdout)}
        machine.finished={finished=true}
        let seed=URL(fileURLWithPath:args[2])
        let files=seed.lastPathComponent=="seed.iso" ? try LinuxFiles.checked(seed.deletingLastPathComponent()):nil
        try machine.boot(dir,seed:seed,linux:files)
        let limit=Date(timeIntervalSinceNow:680)
        while !finished && Date()<limit {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.25))}
        guard ready,finished,!machine.channel.available else {exit(5)}
        print("PASS graceful offline shutdown")
    }
}
