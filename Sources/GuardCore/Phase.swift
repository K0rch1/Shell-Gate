public struct Reports: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let barrier = Reports(rawValue: 1)
    public static let tunnel = Reports(rawValue: 2)
    public static let route = Reports(rawValue: 4)
    public static let endpoint = Reports(rawValue: 8)
    public static let all: Reports = [.barrier, .tunnel, .route, .endpoint]

    var failure: Failure? {
        guard contains(.barrier) else { return .barrier }
        guard contains(.tunnel) else { return .offline }
        guard contains(.route) else { return .route }
        guard contains(.endpoint) else { return .unreachable }
        return self == .all ? nil : .barrier
    }
}

public enum Failure: String, CaseIterable, Equatable, Sendable {
    case barrier, offline, route, unreachable, expired, sleep, networkChanged, manual, channel

    public var message: String {
        switch self {
        case .barrier: "Ограничитель недоступен. Повторите проверку."
        case .offline: "Связь прервалась. Повторите проверку."
        case .route: "Маршрут изменился. Проверьте его заново."
        case .unreachable: "Нет ответа. Попробуйте ещё раз."
        case .expired: "Время ожидания истекло. Повторите проверку."
        case .sleep: "После сна нужна новая проверка."
        case .networkChanged: "Сеть изменилась. Нужна новая проверка."
        case .manual: "Подключение отключено вручную."
        case .channel: "Канал не отвечает. Повторите проверку."
        }
    }
}

public enum Phase: Equatable, Sendable {
    case ready, checking, online, blocked(Failure)

    public var title: String {
        switch self {
        case .ready: "Всё готово к проверке"
        case .checking: "Проверяем условия"
        case .online: "Канал открыт"
        case .blocked: "Канал закрыт"
        }
    }
    public var action: String {
        switch self {
        case .ready: "Начать проверку"
        case .checking: "Отменить"
        case .online: "Остановить"
        case .blocked: "Проверить снова"
        }
    }
}
