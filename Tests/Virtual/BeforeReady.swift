import Foundation
import GateCore

@main struct BeforeReady {
    static func main() throws {
        for ready in [false,true] {
            let vm=try Room(URL(fileURLWithPath:"Resources/PortGuard.sb"))
            vm.ready=ready
            vm.pending=UUID()
            vm.receive(.rootDisk)
            precondition(!vm.halted && vm.wants && vm.pending != nil)
            vm.receive(.diskError)
            vm.report("READY")
            vm.tick()
            guard vm.halted && !vm.wants && !vm.ready && vm.pending==nil &&
                  !vm.channel.available && vm.issue?.rawValue=="D06" else {
                print("FAIL filesystem error ignored")
                exit(2)
            }
        }
        print("PASS filesystem error cancels pending work before and after readiness")
        let run = try Room(URL(fileURLWithPath: "Resources/PortGuard.sb"))
        var stopped = false
        run.update = { state,_ in if state == "OFF" { stopped = true } }
        run.signalTime = .now - .seconds(135)
        run.tick()
        guard run.wants && !stopped else { print("FAIL normal cold boot rejected at 135 s");exit(3) }
        run.signalTime = .now - .seconds(600)
        run.tick()
        guard stopped && !run.wants && !run.channel.available else {
            print("FAIL still waiting after 600 s without READY")
            exit(1)
        }
        run.report("READY")
        guard !run.wants && !run.channel.available && run.pending==nil else { exit(2) }
        print("PASS no indefinite wait or late connection before READY")
    }
}
