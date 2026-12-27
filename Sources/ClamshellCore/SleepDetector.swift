import Foundation

/// Detects sleep by comparing a clock that keeps counting during sleep with one that stops.
public struct SleepDetector: Sendable {
    public static let threshold: TimeInterval = 1

    private var lastOffset: TimeInterval?

    public init() {}

    /// Returns how long the Mac slept since the previous call, or nil if it did not.
    public mutating func update(continuous: TimeInterval, uptime: TimeInterval) -> TimeInterval? {
        let offset = continuous - uptime
        defer { lastOffset = offset }
        guard let lastOffset, offset - lastOffset >= Self.threshold else { return nil }
        return offset - lastOffset
    }

    public mutating func update() -> TimeInterval? {
        update(continuous: Clock.continuous(), uptime: Clock.uptime())
    }

    public static func describe(_ duration: TimeInterval) -> String {
        let seconds = Int(duration.rounded())
        if seconds >= 3600 { return "\(seconds / 3600)h \(seconds % 3600 / 60)m" }
        if seconds >= 60 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds)s"
    }
}

public enum Clock {
    /// Seconds since boot, including sleep.
    public static func continuous() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9
    }

    /// Seconds since boot, excluding sleep.
    public static func uptime() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
    }
}
