import ClamshellCore
import Foundation
import IOKit
import IOKit.ps
import os

/// Applies the policy at startup, on power and lid events, and on a timer. Runs on the main thread.
final class Daemon {
    private static let interval: TimeInterval = 10
    /// kIOPMMessageClamshellStateChange, a macro in IOKit/pwr_mgt/IOPM.h that Swift can't import.
    private static let clamshellStateChange: UInt32 = 0xE003_4100

    private let log = Logger(subsystem: Service.subsystem, category: "daemon")
    private var policy = Policy()
    private var sleepDetector = SleepDetector()
    private var lastState: SystemState?
    private var recheckTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []
    private var notificationPort: IONotificationPortRef?
    private var lidNotification: io_object_t = IO_OBJECT_NULL

    func run() -> Never {
        log.notice("daemon started")
        handleSignals()
        watchPowerSource()
        watchLid()
        Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [unowned self] _ in pass() }
        pass()
        while true { RunLoop.main.run() }
    }

    // MARK: Passes

    private func pass() {
        reportSleep()
        recheckTimer?.invalidate()
        recheckTimer = nil

        // A confirmed flag change can make another action possible, so evaluate once more after it.
        if apply() { _ = apply() }
    }

    /// Returns true if the sleep flag was changed.
    private func apply() -> Bool {
        let state = observe()
        let decision = policy.evaluate(state, now: Clock.uptime())
        var changedFlag = false

        for action in decision.actions {
            do {
                switch action {
                case .setSleepBlocked(let blocked):
                    try PowerControl.setSleepBlocked(blocked)
                    log.notice("sleep \(blocked ? "blocked" : "allowed", privacy: .public)")
                    lastState?.sleepBlocked = blocked
                    changedFlag = true
                case .turnDisplayOff:
                    try PowerControl.turnDisplayOff()
                    log.notice("display off requested")
                case .sleep:
                    log.notice("sleep requested: lid closed on battery")
                    try PowerControl.sleepNow()
                    policy.sleepRequestSucceeded()
                }
            } catch {
                log.error("\(String(describing: error), privacy: .public)")
            }
        }

        if let delay = decision.recheckAfter {
            recheckTimer?.invalidate()
            recheckTimer = Timer.scheduledTimer(withTimeInterval: delay + 0.05, repeats: false) { [unowned self] _ in
                pass()
            }
        }
        return changedFlag
    }

    /// Reads the state and logs what changed since the last read.
    private func observe() -> SystemState {
        let state = SystemState.current()
        if state.power != lastState?.power {
            log.notice("power: \(state.power.rawValue, privacy: .public)")
        }
        if lastState == nil || state.lidClosed != lastState?.lidClosed {
            log.notice("lid \(describeLid(state.lidClosed), privacy: .public)")
        }
        lastState = state
        return state
    }

    private func reportSleep() {
        guard let duration = sleepDetector.update() else { return }
        let length = SleepDetector.describe(duration)
        if lastState?.power == .ac, lastState?.sleepBlocked == true {
            log.error("slept while sleep was blocked, for \(length, privacy: .public)")
        } else {
            log.notice("woke after \(length, privacy: .public) asleep")
        }
    }

    // MARK: Events

    private func watchPowerSource() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            Unmanaged<Daemon>.fromOpaque(context!).takeUnretainedValue().pass()
        }, context)?.takeRetainedValue() else {
            log.error("can't watch power source events, using the timer only")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func watchLid() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { if service != IO_OBJECT_NULL { IOObjectRelease(service) } }
        guard service != IO_OBJECT_NULL, let port = IONotificationPortCreate(kIOMainPortDefault) else {
            log.error("can't watch lid events, using the timer only")
            return
        }
        notificationPort = port
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .defaultMode)

        let result = IOServiceAddInterestNotification(port, service, kIOGeneralInterest, { context, _, message, _ in
            guard message == Daemon.clamshellStateChange else { return }
            Unmanaged<Daemon>.fromOpaque(context!).takeUnretainedValue().pass()
        }, Unmanaged.passUnretained(self).toOpaque(), &lidNotification)
        if result != KERN_SUCCESS {
            log.error("can't watch lid events, using the timer only")
        }
    }

    private func handleSignals() {
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [unowned self] in stop() }
            source.resume()
            signalSources.append(source)
        }
    }

    private func stop() -> Never {
        do {
            try PowerControl.setSleepBlocked(false)
            log.notice("daemon stopped, sleep allowed")
            exit(0)
        } catch {
            log.error("daemon stopped, but sleep may still be blocked: \(String(describing: error), privacy: .public)")
            exit(1)
        }
    }
}

func describeLid(_ closed: Bool?) -> String {
    closed.map { $0 ? "closed" : "open" } ?? "unknown"
}
