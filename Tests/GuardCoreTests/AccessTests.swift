import Darwin
import Foundation
import Testing
@testable import GuardCore

private final class TestTime: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Duration = .zero
    func now() -> Duration { lock.withLock { value } }
    func advance(_ duration: Duration) { lock.withLock { value += duration } }
}

private func authorize(_ gate: AccessGate) throws {
    let attempt = try #require(gate.begin())
    #expect(gate.finish(attempt, reports: .all))
    #expect(gate.phase == .online)
    #expect(gate.exchange())
}

@Suite("Доступ по свежим результатам")
struct AccessTests {
    @Test("A · До полной проверки данные не передаются")
    func closedInitially() throws {
        let gate = AccessGate()
        #expect(gate.phase == .ready)
        #expect(!gate.exchange())
        #expect(gate.renew() == nil)
        let attempt = try #require(gate.begin())
        #expect(gate.begin() == nil)
        #expect(gate.phase == .checking)
        #expect(!gate.exchange())
        #expect(gate.finish(attempt, reports: .all))
        #expect(gate.begin() == nil)
        #expect(gate.exchange())
        #expect(gate.roundTrips == 2)
        gate.stop()
        #expect(gate.phase == .ready)
        #expect(!gate.exchange())
    }

    @Test("B · Все комбинации при запуске и повторной проверке", arguments: 0...15)
    func permissions(mask: Int) throws {
        let gate = AccessGate()
        let reports = Reports(rawValue: UInt8(mask))
        let good = mask == 15
        let first = try #require(gate.begin())
        #expect(gate.finish(first, reports: reports) == good)
        #expect(gate.exchange() == good)
        if !good { try authorize(gate) }
        let renewal = try #require(gate.renew())
        #expect(gate.renew() == nil)
        #expect(gate.finish(renewal, reports: reports) == good)
        #expect(gate.exchange() == good)
        if !good { try authorize(gate) }
    }

    @Test("B · Неизвестный отчёт никогда не считается полным")
    func unknownReport() throws {
        let gate = AccessGate()
        let ticket = try #require(gate.begin())
        #expect(!gate.finish(ticket, reports: Reports(rawValue: 255)))
        #expect(!gate.exchange())
    }

    @Test("C · Запоздалый ответ старой попытки и чужой ответ отклоняются")
    func wrongTicket() throws {
        let gate = AccessGate()
        let next = AccessGate()
        let old = try #require(gate.begin())
        let foreign = try #require(next.begin())
        gate.stop()
        let current = try #require(gate.begin())
        #expect(!gate.finish(old, reports: .all))
        #expect(!gate.finish(foreign, reports: .all))
        #expect(!gate.exchange())
        #expect(gate.phase == .checking)
        #expect(gate.finish(current, reports: .all))
        #expect(gate.exchange())
        #expect(!gate.finish(current, reports: .all))
        #expect(gate.phase == .online)
    }

    @Test("C · Границы времени при запуске и действующей сессии")
    func exactDeadlines() throws {
        let clock = TestTime()
        let gate = AccessGate(now: clock.now)
        let timedOut = try #require(gate.begin())
        clock.advance(.seconds(5))
        #expect(!gate.finish(timedOut, reports: .all))
        #expect(gate.phase == .blocked(.expired))
        let fresh = try #require(gate.begin())
        clock.advance(.milliseconds(4999))
        #expect(gate.finish(fresh, reports: .all))
        clock.advance(.milliseconds(14999))
        #expect(gate.exchange())
        clock.advance(.milliseconds(1))
        #expect(!gate.exchange())
        #expect(gate.phase == .blocked(.expired))
        #expect(gate.renew() == nil)
    }

    @Test("C · Новая проверка не даёт дополнительного времени до ответа")
    func silentOrReplayed() throws {
        let clock = TestTime()
        let gate = AccessGate(now: clock.now)
        try authorize(gate)
        clock.advance(.seconds(14))
        let renewal = try #require(gate.renew())
        clock.advance(.seconds(1))
        #expect(!gate.finish(renewal, reports: .all))
        #expect(!gate.exchange())
        try authorize(gate)
        let silent = try #require(gate.renew())
        clock.advance(.seconds(5))
        #expect(!gate.exchange())
        #expect(!gate.finish(silent, reports: .all))
        #expect(gate.phase == .blocked(.expired))
    }

    @Test("C · Свежие проверки поддерживают долгий обмен, дубликаты не продлевают")
    func healthyLongSession() throws {
        let clock = TestTime()
        let gate = AccessGate(now: clock.now)
        try authorize(gate)
        for _ in 1...720 {
            clock.advance(.seconds(5))
            let renewal = try #require(gate.renew())
            #expect(gate.finish(renewal, reports: .all))
            #expect(gate.exchange())
        }
        let used = try #require(gate.renew())
        #expect(gate.finish(used, reports: .all))
        clock.advance(.seconds(14))
        #expect(!gate.finish(used, reports: .all))
        clock.advance(.seconds(1))
        #expect(!gate.exchange())
    }

    @Test("D, E · Отзыв до старта и во время работы", arguments: Failure.allCases)
    func interruptions(_ fault: Failure) throws {
        let gate = AccessGate()
        let first = try #require(gate.begin())
        gate.interrupt(fault)
        #expect(!gate.finish(first, reports: .all))
        #expect(!gate.exchange())
        #expect(gate.phase == .blocked(fault))
        try authorize(gate)
        let renewal = try #require(gate.renew())
        gate.interrupt(fault)
        #expect(!gate.exchange())
        #expect(!gate.finish(renewal, reports: .all))
        #expect(gate.phase == .blocked(fault))
        #expect(gate.renew() == nil)
        try authorize(gate)
    }

    @Test("D, F · Разрыв виден второму концу сокета, контрольный канал жив")
    func kernelEOF() throws {
        let pipe = try LocalPair()
        let observer = try #require(pipe.duplicateReceiver())
        defer { Darwin.close(observer) }
        let gate = AccessGate(makeChannel: { pipe })
        let other = AccessGate()
        try authorize(gate)
        try authorize(other)
        var byte: UInt8 = 0
        let live = recv(observer, &byte, 1, MSG_DONTWAIT)
        let waitError = errno
        #expect(live == -1 && waitError == EWOULDBLOCK)
        gate.interrupt(.networkChanged)
        #expect(recv(observer, &byte, 1, MSG_DONTWAIT) == 0)
        #expect(!gate.exchange())
        #expect(!pipe.exchange())
        #expect(other.exchange())
        #expect(other.phase == .online)
    }

    @Test("G · Невозможно создать канал")
    func unavailableChannel() throws {
        struct NoPipe: Error {}
        let gate = AccessGate(makeChannel: { throw NoPipe() })
        let ticket = try #require(gate.begin())
        #expect(!gate.finish(ticket, reports: .all))
        #expect(gate.phase == .blocked(.channel))
        #expect(!gate.exchange())
    }

    @Test("G · Ошибка живого транспорта немедленно отзывает разрешение")
    func closedPipe() throws {
        let pipe = try LocalPair()
        let gate = AccessGate(makeChannel: { pipe })
        try authorize(gate)
        pipe.close()
        pipe.close()
        #expect(!gate.exchange())
        #expect(gate.phase == .blocked(.channel))
        #expect(gate.renew() == nil)
    }

    @Test("G · Нулевые и отрицательные интервалы запрещены")
    func invalidLimits() {
        for bad: Duration in [.zero, .seconds(-1)] {
            #expect(AccessGate(timeout: bad).begin() == nil)
            #expect(AccessGate(validFor: bad).begin() == nil)
        }
    }

    @Test("G · Повторные циклы, остановка и освобождение дескрипторов")
    func restart() throws {
        let gate = AccessGate()
        for _ in 1...500 {
            try authorize(gate)
            gate.stop()
            gate.stop()
            #expect(gate.phase == .ready)
            #expect(!gate.exchange())
        }
        try authorize(gate)
    }

    @Test("G · Параллельные устаревшие ответы не возобновляют обмен")
    func concurrentReplies() throws {
        let gate = AccessGate()
        try authorize(gate)
        let old = try #require(gate.renew())
        DispatchQueue.concurrentPerform(iterations: 128) { i in
            if i == 0 { gate.interrupt(.manual) }
            else { _ = gate.finish(old, reports: .all) }
        }
        #expect(gate.phase == .blocked(.manual))
        #expect(!gate.exchange())
        try authorize(gate)
    }

    @Test("H · Ясное основное действие и подсказки")
    func display() {
        #expect(Phase.ready.action == "Начать проверку")
        #expect(Phase.checking.action == "Отменить")
        #expect(Phase.online.action == "Остановить")
        for fault in Failure.allCases {
            let blocked = Phase.blocked(fault)
            #expect(blocked.action == "Проверить снова")
            #expect(!fault.message.isEmpty)
            #expect(blocked.title != Phase.online.title)
        }
    }
}
