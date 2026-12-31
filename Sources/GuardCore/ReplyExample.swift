import Foundation

public struct ReplyExample: Equatable, Identifiable, Sendable {
    public enum Stage: Sendable { case receiving, interrupted, completed }
    public enum Action: Sendable { case check, wait, newRequest, done }
    public func action(for phase: Phase) -> Action {
        switch phase {
        case .ready, .blocked: return .check
        case .checking: return .wait
        case .online:
            if stage == .receiving { return .wait }
            if stage == .interrupted && requests == 1 { return .newRequest }
            return .done
        }
    }
    public let id = UUID()
    static let first = ["Запустите тесты.", " Просмотрите отчёт.", " Запишите результат."]
    static let second = ["Новый запрос получен.", " Связь работает."]
    public internal(set) var stage = Stage.receiving
    public internal(set) var parts: [String] = []
    public internal(set) var newParts: [String] = []
    public internal(set) var draft = "А если тесты не пройдут?"
    public internal(set) var requests = 1
}

enum SampleReader { case local, peer }
