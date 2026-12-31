import Testing
@testable import GuardCore

@Suite("Состояния экрана")
struct ScreenTests {
    @Test("L · Активный экран не притворяется защитой настоящего приложения")
    func demoOnly() {
        let model = ScreenState(phase: .online, completed: .all, roundTrips: 3)
        #expect(model.label == "Демо")
        #expect(model.rows.count == 4)
        #expect(model.rows.allSatisfy { $0.status == .passed })
        #expect(model.button == "Остановить")
        #expect(model.caption.contains("Claude"))
        #expect(model.caption.contains("VPN"))
    }

    @Test("L · Отозванное разрешение снимает все старые галочки", arguments: Failure.allCases)
    func revoked(_ fault: Failure) {
        let model = ScreenState(phase: .blocked(fault), completed: .all, roundTrips: 19)
        #expect(model.rows.filter { $0.status == .failed }.count == 1)
        #expect(model.rows.first { $0.status == .failed }?.check == fault.report)
        #expect(!model.rows.contains { $0.status == .passed })
        #expect(model.button == "Проверить снова")
    }

    @Test("L · Проверяем только одно условие за раз")
    func partial() {
        let model = ScreenState(phase: .checking, completed: [.barrier, .tunnel], roundTrips: 0)
        #expect(model.rows.map(\.status) == [.passed, .passed, .waiting, .idle])
        let paused = ScreenState(phase: .online, completed: .all, roundTrips: 1, reportsPaused: true)
        #expect(paused.title != Phase.online.title)
        #expect(paused.rows.last?.status == .waiting)
    }
}
