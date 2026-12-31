public struct ScreenState: Sendable {
    public struct Row: Sendable, Identifiable {
        public enum Status: Sendable { case idle, waiting, passed, failed }
        public let check: Reports
        public let name: String
        public let symbol: String
        public let status: Status
        public var id: UInt8 { check.rawValue }
    }

    public let phase: Phase
    public let reportsPaused: Bool
    public let rows: [Row]
    public let roundTrips: Int
    public let label = "Демо"
    public let caption = "Локальный тест без подключения к VPN и Claude"
    public var title: String { reportsPaused ? "Ждём ответа" : phase.title }
    public var button: String { phase.action }

    public var subtitle: String {
        if reportsPaused { return "Проверяем срок действия последнего ответа." }
        switch phase {
        case .ready: return "Для начала нужна новая проверка."
        case .checking: return "Пока идёт проверка, канал закрыт."
        case .online: return "Тестовые данные проходят в обе стороны."
        case .blocked(let failure): return failure.message
        }
    }

    public init(phase: Phase, completed: Reports, roundTrips: Int, reportsPaused: Bool = false) {
        self.phase = phase
        let pending = reportsPaused && phase == .online
        self.reportsPaused = pending
        self.roundTrips = roundTrips
        let definitions: [(Reports, String, String)] = [
            (.barrier, "Ограничитель", "lock.shield"),
            (.tunnel, "Соединение", "link"),
            (.route, "Маршрут", "point.topleft.down.to.point.bottomright.curvepath"),
            (.endpoint, "Обмен данными", "arrow.left.arrow.right")
        ]
        var inProgress = false
        rows = definitions.map { check, name, symbol in
            let status: Row.Status
            switch phase {
            case .blocked(let cause): status = cause.report == check ? .failed : .idle
            case .ready: status = .idle
            case .checking:
                if completed.contains(check) { status = .passed }
                else if !inProgress { status = .waiting; inProgress = true }
                else { status = .idle }
            case .online:
                status = pending && check == .endpoint ? .waiting : .passed
            }
            return Row(check: check, name: name, symbol: symbol, status: status)
        }
    }
}
