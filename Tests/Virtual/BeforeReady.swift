import Foundation
import GateCore

@main struct BeforeReady {
    static func main() throws {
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
