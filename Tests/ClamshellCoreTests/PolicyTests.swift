@testable import ClamshellCore
import Testing

private func state(
    _ power: PowerSource, closed: Bool? = false, causesSleep: Bool? = true, blocked: Bool?
) -> SystemState {
    SystemState(power: power, lidClosed: closed, lidCloseCausesSleep: causesSleep, sleepBlocked: blocked)
}

@Suite struct PolicyTests {
    var policy = Policy()

    @Test mutating func blocksSleepOnAC() {
        #expect(policy.evaluate(state(.ac, blocked: false), now: 0).actions == [.setSleepBlocked(true)])
        #expect(policy.evaluate(state(.ac, blocked: true), now: 1).actions == [])
    }

    @Test(arguments: [PowerSource.battery, .unknown])
    func allowsSleepOffAC(power: PowerSource) {
        var policy = Policy()
        #expect(policy.evaluate(state(power, blocked: true), now: 0).actions == [.setSleepBlocked(false)])
        #expect(policy.evaluate(state(power, blocked: false), now: 1).actions == [])
    }

    @Test mutating func writesWhenFlagIsUnreadable() {
        #expect(policy.evaluate(state(.battery, blocked: nil), now: 0).actions == [.setSleepBlocked(false)])
    }

    @Test mutating func turnsDisplayOffOncePerLidClose() {
        let closed = state(.ac, closed: true, blocked: true)
        #expect(policy.evaluate(closed, now: 0) == .init(actions: [], recheckAfter: 1))
        #expect(policy.evaluate(closed, now: 1).actions == [.turnDisplayOff])
        #expect(policy.evaluate(closed, now: 20) == .init())
        _ = policy.evaluate(state(.ac, blocked: true), now: 21)
        _ = policy.evaluate(closed, now: 22)
        #expect(policy.evaluate(closed, now: 23).actions == [.turnDisplayOff])
    }

    @Test mutating func leavesDisplayAloneInNativeClosedLidMode() {
        let docked = state(.ac, closed: true, causesSleep: false, blocked: true)
        _ = policy.evaluate(docked, now: 0)
        #expect(policy.evaluate(docked, now: 60) == .init())
    }

    @Test mutating func sleepsWhenUnpluggedWithLidClosed() {
        _ = policy.evaluate(state(.ac, closed: true, blocked: true), now: 0)
        #expect(policy.evaluate(state(.battery, closed: true, blocked: true), now: 10).actions == [.setSleepBlocked(false)])
        let allowed = state(.battery, closed: true, blocked: false)
        #expect(policy.evaluate(allowed, now: 11) == .init(actions: [], recheckAfter: 5))
        #expect(policy.evaluate(allowed, now: 16).actions == [.sleep])
    }

    @Test mutating func retriesSleepUntilItSucceedsThenLeavesWakesAlone() {
        let allowed = state(.battery, closed: true, blocked: false)
        _ = policy.evaluate(allowed, now: 0)
        #expect(policy.evaluate(allowed, now: 5).actions == [.sleep])
        #expect(policy.evaluate(allowed, now: 15).actions == [.sleep])
        policy.sleepRequestSucceeded()
        #expect(policy.evaluate(allowed, now: 60) == .init())
    }

    @Test mutating func sleepsAfterRestartOnBatteryWithLidClosed() {
        #expect(policy.evaluate(state(.battery, closed: true, blocked: true), now: 0).actions == [.setSleepBlocked(false)])
        let allowed = state(.battery, closed: true, blocked: false)
        _ = policy.evaluate(allowed, now: 1)
        #expect(policy.evaluate(allowed, now: 6).actions == [.sleep])
    }

    @Test mutating func leavesNormalLidCloseToMacOS() {
        _ = policy.evaluate(state(.battery, blocked: false), now: 0)
        let closed = state(.battery, closed: true, blocked: false)
        _ = policy.evaluate(closed, now: 1)
        #expect(policy.evaluate(closed, now: 60) == .init())
    }

    @Test mutating func replacingThePlugCancelsSleep() {
        let allowed = state(.battery, closed: true, blocked: false)
        _ = policy.evaluate(allowed, now: 0)
        #expect(policy.evaluate(state(.ac, closed: true, blocked: false), now: 3).actions == [.setSleepBlocked(true)])
        #expect(policy.evaluate(allowed, now: 6) == .init(actions: [], recheckAfter: 5))
    }

    @Test(arguments: [
        state(.battery, closed: true, blocked: true),
        state(.battery, closed: nil, blocked: false),
        state(.battery, closed: true, causesSleep: false, blocked: false),
        state(.unknown, closed: true, blocked: false),
    ])
    func neverForcesSleepWhenUnsure(state: SystemState) {
        var policy = Policy()
        _ = policy.evaluate(state, now: 0)
        #expect(!policy.evaluate(state, now: 60).actions.contains(.sleep))
    }
}
