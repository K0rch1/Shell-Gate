import Foundation
import Darwin
import Testing
@testable import GuardCore

@Suite("Приёмка демонстрации")
struct ReviewTests {
    @MainActor @Test("M · Сценарий в покое и после блокировки сохраняет исходную причину",
                     arguments: [Failure.manual, .sleep, .networkChanged, .offline, .barrier, .unreachable])
    func scenarioIdentity(_ reason: Failure) async throws {
        let controller = DemoController(step: .milliseconds(2), interval: .milliseconds(20))
        for _ in 0..<2 {
            controller.inject(reason)
            let until = ContinuousClock.now + .seconds(1)
            while controller.phase == .checking && ContinuousClock.now < until {
                try await Task.sleep(for: .milliseconds(4))
            }
            #expect(controller.phase == .blocked(reason))
            #expect(!controller.monitorActive)
        }
        controller.performAction()
        let until = ContinuousClock.now + .seconds(1)
        while controller.phase == .checking && ContinuousClock.now < until {
            try await Task.sleep(for: .milliseconds(4))
        }
        #expect(controller.phase == .online)
        controller.stop()
    }

    @MainActor @Test("N · Реальные интервалы таймера, пропуск подтверждения и восстановление",
                     .enabled(if: ProcessInfo.processInfo.environment["RUN_REAL_TIME"] == "1"))
    func elapsedTime() async throws {
        let gate = AccessGate()
        let controller = DemoController(gate: gate)
        let start = ContinuousClock.now
        controller.performAction()
        try await Task.sleep(for: .seconds(1.5))
        try #require(controller.phase == .online)
        #expect(controller.roundTrips == 1)
        let cpuBegin = clock()
        try await Task.sleep(for: .seconds(5.4))
        let cpuTime = Double(clock() - cpuBegin) / Double(CLOCKS_PER_SEC)
        try #require(controller.roundTrips == 2)
        print("Healthy timer window 5.4 s, process CPU time \(cpuTime) s")
        controller.suspendReports()
        try await Task.sleep(for: .seconds(15.4))
        #expect(!gate.exchange())
        let deadline = ContinuousClock.now + .seconds(5)
        while controller.phase == .online && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(controller.phase == .blocked(.expired))
        #expect(!controller.monitorActive)
        controller.performAction()
        try await Task.sleep(for: .seconds(1.4))
        try #require(controller.phase == .online)
        #expect(gate.exchange())
        controller.inject(.offline)
        #expect(!gate.exchange())
        #expect(controller.phase == .blocked(.offline))
        print("Real timers tested for \(start.duration(to: .now))")
    }
}
