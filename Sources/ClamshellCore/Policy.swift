import Foundation

public enum PowerSource: String, Sendable {
    case ac = "AC"
    case battery
    case unknown
}

/// What the daemon can see. A nil value could not be read.
public struct SystemState: Equatable, Sendable {
    public var power: PowerSource
    public var lidClosed: Bool?
    /// False when macOS is in its own closed-lid mode, for example with an external display.
    public var lidCloseCausesSleep: Bool?
    public var sleepBlocked: Bool?

    public init(power: PowerSource, lidClosed: Bool?, lidCloseCausesSleep: Bool?, sleepBlocked: Bool?) {
        self.power = power
        self.lidClosed = lidClosed
        self.lidCloseCausesSleep = lidCloseCausesSleep
        self.sleepBlocked = sleepBlocked
    }
}

/// Decides what to do for a given state. Makes no system calls.
public struct Policy: Sendable {
    public enum Action: Equatable, Sendable {
        case setSleepBlocked(Bool)
        case turnDisplayOff
        case sleep
    }

    public struct Decision: Equatable, Sendable {
        public var actions: [Action] = []
        /// Seconds until a delayed action is due, if one is waiting.
        public var recheckAfter: TimeInterval?
    }

    public static let displayDelay: TimeInterval = 1
    public static let sleepDelay: TimeInterval = 5

    /// macOS does not re-evaluate a lid that was already closed when sleep was unblocked, so the
    /// daemon has to request that sleep itself. It does so once, to leave later background
    /// wakes alone.
    private var sleepPending = true
    private var sleepDueSince: TimeInterval?
    private var displayDueSince: TimeInterval?
    private var displayHandled = false

    public init() {}

    /// `now` must come from a clock that stops during sleep.
    public mutating func evaluate(_ state: SystemState, now: TimeInterval) -> Decision {
        var decision = Decision()

        let shouldBlock = state.power == .ac
        if state.sleepBlocked != shouldBlock {
            decision.actions.append(.setSleepBlocked(shouldBlock))
        }

        evaluateDisplay(state, now: now, decision: &decision)
        evaluateSleep(state, now: now, decision: &decision)
        return decision
    }

    /// Call when a sleep request succeeded. Until then it is retried.
    public mutating func sleepRequestSucceeded() {
        sleepPending = false
        sleepDueSince = nil
    }

    private mutating func evaluateDisplay(_ state: SystemState, now: TimeInterval, decision: inout Decision) {
        guard state.power == .ac, state.sleepBlocked == true,
              state.lidClosed == true, state.lidCloseCausesSleep == true else {
            displayDueSince = nil
            displayHandled = false
            return
        }
        guard !displayHandled else { return }

        let since = displayDueSince ?? now
        displayDueSince = since
        let remaining = Self.displayDelay - (now - since)
        if remaining <= 0 {
            displayHandled = true
            decision.actions.append(.turnDisplayOff)
        } else {
            decision.recheckAfter = remaining
        }
    }

    private mutating func evaluateSleep(_ state: SystemState, now: TimeInterval, decision: inout Decision) {
        if state.power == .ac {
            sleepPending = true
        } else if state.lidClosed == false, state.sleepBlocked == false {
            // macOS handles the next lid close itself.
            sleepPending = false
        }

        guard sleepPending, state.power == .battery, state.sleepBlocked == false,
              state.lidClosed == true, state.lidCloseCausesSleep != false else {
            sleepDueSince = nil
            return
        }

        let since = sleepDueSince ?? now
        sleepDueSince = since
        let remaining = Self.sleepDelay - (now - since)
        if remaining <= 0 {
            decision.actions.append(.sleep)
        } else {
            decision.recheckAfter = remaining
        }
    }
}
