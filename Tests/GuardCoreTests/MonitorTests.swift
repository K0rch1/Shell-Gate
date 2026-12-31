import Darwin
import Foundation
import Testing
@testable import GuardCore

@Suite("Срок действия и окно")
struct MonitorTests {
    @Test("I · Клиент видит EOF после таймаута без обращений к интерфейсу")
    func revokeWithoutPolling() throws {
        let pipe = try LocalPair()
        let gate = AccessGate(validFor: .milliseconds(80), makeChannel: { pipe })
        let receiver = try #require(pipe.duplicateReceiver())
        defer { Darwin.close(receiver) }
        let token = try #require(gate.begin())
        #expect(gate.finish(token, reports: .all))
        var waiting = pollfd(fd: receiver, events: Int16(POLLIN), revents: 0)
        let signalled = poll(&waiting, 1, 1800)
        #expect(signalled == 1)
        var byte: UInt8 = 0
        #expect(recv(receiver, &byte, 1, MSG_DONTWAIT) == 0)
        #expect(gate.phase == .blocked(.expired))
    }

    @MainActor
    private func awaitState(_ ready: () -> Bool) async throws {
        let until = ContinuousClock.now + .seconds(3)
        while !ready() && ContinuousClock.now < until { try await Task.sleep(for: .milliseconds(5)) }
        try #require(ready())
    }

    @MainActor @Test("J · Возобновление только вручную после каждого типа отказа", arguments: Failure.allCases)
    func manualRecovery(_ fault: Failure) async throws {
        let controller = DemoController(step: .milliseconds(2), interval: .milliseconds(15))
        #expect(controller.phase == .ready)
        controller.performAction()
        #expect(controller.phase == .checking)
        try await awaitState { controller.phase == .online && controller.roundTrips >= 2 }
        #expect(controller.completed == .all)
        controller.inject(fault)
        #expect(controller.phase == .blocked(fault))
        #expect(!controller.monitorActive)
        #expect(controller.completed != .all)
        let count = controller.roundTrips
        try await Task.sleep(for: .milliseconds(55))
        #expect(controller.roundTrips == count)
        #expect(controller.phase == .blocked(fault))
        controller.performAction()
        #expect(controller.completed.isEmpty)
        try await awaitState { controller.phase == .online }
        #expect(controller.monitorActive)
        controller.performAction()
        #expect(controller.phase == .ready)
        #expect(!controller.monitorActive)
    }

    @MainActor @Test("K · Отмена и сон не позволяют старой задаче открыть канал")
    func cancelledCheck() async throws {
        let controller = DemoController(step: .milliseconds(5), interval: .milliseconds(15))
        controller.performAction()
        controller.performAction()
        try await Task.sleep(for: .milliseconds(70))
        #expect(controller.phase == .ready)
        #expect(controller.roundTrips == 0)
        controller.performAction()
        controller.interrupt(.sleep)
        try await Task.sleep(for: .milliseconds(70))
        #expect(controller.phase == .blocked(.sleep))
        #expect(controller.roundTrips == 0)
        controller.performAction()
        try await awaitState { controller.phase == .online }
        controller.interrupt(.networkChanged)
        #expect(controller.phase == .blocked(.networkChanged))
        #expect(!controller.monitorActive)
    }

    @MainActor @Test("K · Неудачный отчёт на старте определяет первое условие отказа")
    func rejectedStart() async throws {
        for item: (Reports, Failure) in [(.barrier, .barrier), (.tunnel, .offline), (.route, .route), (.endpoint, .unreachable)] {
            let controller = DemoController(step: .milliseconds(2), interval: .milliseconds(15))
            controller.start(reports: Reports.all.subtracting(item.0))
            try await awaitState { controller.phase == .blocked(item.1) }
            #expect(controller.roundTrips == 0)
            #expect(!controller.monitorActive)
            controller.performAction()
            try await awaitState { controller.phase == .online }
            controller.stop()
        }
    }

    @MainActor @Test("K · Отсутствие подтверждений приводит к блокировке")
    func stalledMonitor() async throws {
        let gate = AccessGate(validFor: .milliseconds(110))
        let controller = DemoController(gate: gate, step: .milliseconds(2), interval: .milliseconds(15))
        controller.performAction()
        try await awaitState { controller.phase == .online }
        controller.suspendReports()
        try await awaitState { controller.phase == .blocked(.expired) }
        #expect(!gate.exchange())
        #expect(!controller.monitorActive)
    }
}
