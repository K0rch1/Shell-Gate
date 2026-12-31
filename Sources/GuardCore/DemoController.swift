import Foundation
import Combine

public extension Failure {
    var report: Reports {
        switch self {
        case .barrier: .barrier
        case .offline, .manual, .sleep: .tunnel
        case .route, .networkChanged: .route
        case .expired, .unreachable, .channel: .endpoint
        }
    }
}

/// Only the reports are simulated. Each accepted verification must include an
/// actual socket round trip. No process launching or external network requests.
@MainActor public final class DemoController: ObservableObject {
    @Published public private(set) var phase: Phase = .ready
    @Published public private(set) var completed: Reports = []
    @Published public private(set) var roundTrips = 0
    @Published public private(set) var reportsPaused = false
    @Published public private(set) var example: ReplyExample?
    private let gate: AccessGate
    private let step: Duration
    private let interval: Duration
    private let fragmentDelay: Duration
    private var exampleJob: Task<Void, Never>?
    private var job: Task<Void, Never>?
    public var monitorActive: Bool { job != nil && phase == .online }

    public init(gate: AccessGate = AccessGate(), step: Duration = .milliseconds(220),
                interval: Duration = .seconds(5), fragmentDelay: Duration = .milliseconds(700)) {
        self.gate = gate
        self.step = step
        self.interval = interval
        self.fragmentDelay = fragmentDelay
    }

    deinit {
        job?.cancel()
        exampleJob?.cancel()
    }

    public func performAction() {
        switch phase {
        case .checking, .online: stop()
        case .ready, .blocked: start()
        }
    }

    public func start(reports: Reports = .all) {
        guard job == nil else { return }
        guard let ticket = gate.begin() else { synchronize(); return }
        completed = []
        roundTrips = 0
        phase = .checking
        reportsPaused = false
        let cadence = step
        job = Task { [weak self] in
            for stage: Reports in [.barrier, .tunnel, .route, .endpoint] {
                do { try await Task.sleep(for: cadence) } catch { return }
                guard !Task.isCancelled, let self else { return }
                if !reports.contains(stage) { break }
                if stage != .endpoint { self.completed.insert(stage) }
            }
            guard !Task.isCancelled, let self else { return }
            self.job = nil
            self.gate.finish(ticket, reports: reports)
            self.synchronize()
            if self.phase == .online { self.watch() }
        }
    }

    public func interrupt(_ fault: Failure) {
        gate.interrupt(fault)
        synchronize()
    }

    public func stop() {
        gate.stop()
        synchronize()
    }

    public func inject(_ fault: Failure) {
        switch phase {
        case .online, .checking: break
        case .ready, .blocked:
            // Preserve the selected cause even when several causes affect
            // the same check (sleep and a manual disconnect, for example).
            guard gate.begin() != nil else { synchronize(); return }
        }
        interrupt(fault)
    }

    public func suspendReports() {
        guard phase == .online else { return }
        reportsPaused = true
    }

    public func beginExample() {
        guard example == nil, phase == .online, !reportsPaused else { return }
        guard let stream = gate.currentStream else { synchronize(); return }
        example = ReplyExample()
        playExample(stream: stream, first: true)
    }

    public func editDraft(_ draft: String) {
        // The example field never leaves this view model.
        example?.draft = draft
    }

    public func requestExample() {
        guard phase == .online, !reportsPaused, let current = example,
              current.stage == .interrupted, current.requests == 1 else { return }
        guard let stream = gate.currentStream else { synchronize(); return }
        example?.requests = 2
        example?.stage = .receiving
        playExample(stream: stream, first: false)
    }

    public func dismissExample() {
        exampleJob?.cancel()
        exampleJob = nil
        example = nil
    }

    private func playExample(stream: UUID, first: Bool) {
        guard let id = example?.id else { return }
        let delay = fragmentDelay
        let chunks = first ? ReplyExample.first : ReplyExample.second
        exampleJob = Task { [weak self] in
            for (index, part) in chunks.enumerated() {
                do { try await Task.sleep(for: delay) } catch { return }
                guard !Task.isCancelled, let self, self.example?.id == id else { return }
                // Force a real stream shutdown before the final example fragment.
                if first && index == 2 {
                    self.interrupt(.offline)
                    return
                }
                guard self.gate.deliver(part, on: stream) else {
                    self.interruptExample()
                    self.synchronize()
                    return
                }
                if first { self.example?.parts.append(part) }
                else { self.example?.newParts.append(part) }
            }
            guard !Task.isCancelled, let self, self.example?.id == id else { return }
            self.example?.stage = .completed
            self.exampleJob = nil
        }
    }

    private func interruptExample() {
        exampleJob?.cancel()
        exampleJob = nil
        if example?.stage == .receiving { example?.stage = .interrupted }
    }

    private func watch() {
        let frequency = interval
        job = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: frequency, tolerance: .milliseconds(1)) } catch { return }
                guard !Task.isCancelled, let self else { return }
                if !self.reportsPaused, let token = self.gate.renew() {
                    self.gate.finish(token, reports: .all)
                }
                self.synchronize()
                if self.phase != .online { return }
            }
        }
    }

    private func synchronize() {
        let current = gate.phase
        if current != .online { interruptExample() }
        roundTrips = gate.roundTrips
        if current == .online {
            completed = .all
        } else if current != .checking {
            job?.cancel()
            job = nil
            reportsPaused = false
            completed = []
        }
        phase = current
    }
}
