import Foundation

public struct Ticket: Equatable, Sendable {
    fileprivate let id = UUID()
}

/// Opening, revocation, checking deadlines and using the stream are serialized
/// by one lock. No caller can retain a token that grants later stream access.
public final class AccessGate: @unchecked Sendable {
    private let lock = NSLock()
    private let now: @Sendable () -> Duration
    private let makeChannel: @Sendable () throws -> LocalPair
    private let timeout: Duration
    private let lifetime: Duration
    private let liveClock: Bool
    private var deadlineTimer: DispatchSourceTimer?
    private var state: Phase = .ready
    private var pending: (id: Ticket, deadline: Duration)?
    private var expiry: Duration?
    private var pipe: LocalPair?
    private var successful = 0

    public convenience init(timeout: Duration = .seconds(5), validFor: Duration = .seconds(15),
                            now: (@Sendable () -> Duration)? = nil) {
        self.init(timeout: timeout, validFor: validFor, now: now, makeChannel: { try LocalPair() })
    }

    init(timeout: Duration = .seconds(5), validFor: Duration = .seconds(15),
         now: (@Sendable () -> Duration)? = nil,
         makeChannel: @escaping @Sendable () throws -> LocalPair) {
        let origin = ContinuousClock.now
        liveClock = now == nil
        self.now = now ?? { origin.duration(to: .now) }
        self.timeout = timeout
        lifetime = validFor
        self.makeChannel = makeChannel
    }

    deinit {
        deadlineTimer?.cancel()
        pipe?.close()
    }

    public var phase: Phase {
        lock.withLock {
            expireIfNeeded()
            return state
        }
    }

    public var roundTrips: Int { lock.withLock { successful } }

    // Renewals retain the stream. Every full restart creates a distinct one.
    var currentStream: UUID? {
        lock.withLock {
            expireIfNeeded()
            return state == .online ? pipe?.id : nil
        }
    }

    func deliver(_ part: String, on stream: UUID, reader: SampleReader = .local) -> Bool {
        lock.withLock {
            expireIfNeeded()
            guard state == .online, let pipe, pipe.id == stream else { return false }
            guard pipe.deliver(part, reader: reader) else { return fail(.channel) }
            expireIfNeeded()
            return state == .online
        }
    }

    public func begin() -> Ticket? {
        lock.withLock {
            expireIfNeeded()
            guard state != .online && state != .checking else { return nil }
            guard timeout > .zero, lifetime > .zero else {
                close(as: .blocked(.expired))
                return nil
            }
            close(as: .checking)
            successful = 0
            return issueTicket()
        }
    }

    public func renew() -> Ticket? {
        lock.withLock {
            expireIfNeeded()
            guard state == .online && pending == nil else { return nil }
            return issueTicket()
        }
    }

    @discardableResult
    public func finish(_ ticket: Ticket, reports: Reports) -> Bool {
        lock.withLock {
            expireIfNeeded()
            guard pending?.id == ticket else { return false }
            if let fault = reports.failure { return fail(fault) }
            if state == .checking {
                do { pipe = try makeChannel() }
                catch { return fail(.channel) }
            }
            expireIfNeeded()
            guard pending?.id == ticket else { return false }
            guard pipe?.exchange() == true else { return fail(.channel) }
            // Do not grant access if the old lease or the request expired
            // while the channel was being opened or the probe was in flight.
            expireIfNeeded()
            guard pending?.id == ticket else { return false }
            pending = nil
            expiry = now() + lifetime
            successful += 1
            state = .online
            armDeadline()
            return true
        }
    }

    public func exchange() -> Bool {
        lock.withLock {
            expireIfNeeded()
            guard state == .online else { return false }
            guard pipe?.exchange() == true else { return fail(.channel) }
            successful += 1
            return true
        }
    }

    public func interrupt(_ fault: Failure) {
        lock.withLock {
            if state == .online || state == .checking { close(as: .blocked(fault)) }
        }
    }

    public func stop() { lock.withLock { close(as: .ready) } }

    private func issueTicket() -> Ticket {
        let ticket = Ticket()
        pending = (ticket, now() + timeout)
        armDeadline()
        return ticket
    }

    // Independent of AppKit's main run loop. No periodic polling when idle.
    // A previously enqueued handler always reads the current deadline.
    private func armDeadline() {
        guard liveClock, let limit = [expiry, pending?.deadline].compactMap({ $0 }).min() else { return }
        let delay = max(.zero, limit - now()).components
        let seconds = Double(delay.seconds) + Double(delay.attoseconds) / 1e18
        if deadlineTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
            timer.setEventHandler { [weak self] in self?.didReachDeadline() }
            deadlineTimer = timer
            timer.activate()
        }
        deadlineTimer?.schedule(deadline: .now() + seconds, leeway: .milliseconds(1))
    }

    private func didReachDeadline() {
        lock.withLock {
            expireIfNeeded()
            armDeadline()
        }
    }

    private func expireIfNeeded() {
        let tick = now()
        if let deadline = pending?.deadline, tick >= deadline { close(as: .blocked(.expired)) }
        if let deadline = expiry, tick >= deadline { close(as: .blocked(.expired)) }
    }

    private func close(as next: Phase) {
        deadlineTimer?.cancel()
        deadlineTimer = nil
        pending = nil
        expiry = nil
        pipe?.close()
        pipe = nil
        state = next
    }

    private func fail(_ fault: Failure) -> Bool {
        close(as: .blocked(fault))
        return false
    }
}
