import GateCore
import Darwin
import Foundation

@main struct Exercise {
    static func main() {
        signal(SIGPIPE,SIG_IGN)
        if CommandLine.arguments.dropFirst().first=="--watch-transport"{exit(GuardProcess.run())}
        let args=CommandLine.arguments
        do {
            let run=try Room(URL(fileURLWithPath:args[3]),test:true)
            guard run.policy.contains("(deny network-outbound)"),run.policy != args[3] else{exit(7)}
            guard Room.pair.configured else {print("Missing pairing");exit(3)}
            let seed=URL(fileURLWithPath:args[2])
            try run.boot(URL(fileURLWithPath:args[1]),seed:seed,linux:LinuxFiles.checked(seed.deletingLastPathComponent()))
            DispatchQueue.main.asyncAfter(deadline:.now()+1250){run.stop();print("TEST_TIMEOUT");exit(75)}
            withExtendedLifetime(run){ RunLoop.main.run() }
        } catch {print(error.localizedDescription);exit(1)}
    }
}
