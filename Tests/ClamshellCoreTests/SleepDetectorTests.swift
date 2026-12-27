@testable import ClamshellCore
import Testing

@Suite struct SleepDetectorTests {
    @Test func reportsOnlyTimeAsleep() {
        var detector = SleepDetector()
        #expect(detector.update(continuous: 500, uptime: 100) == nil)
        #expect(detector.update(continuous: 510, uptime: 110) == nil)
        #expect(detector.update(continuous: 620, uptime: 120) == 100)
        #expect(detector.update(continuous: 630, uptime: 130) == nil)
    }

    @Test func ignoresGapsUnderTheThreshold() {
        var detector = SleepDetector()
        _ = detector.update(continuous: 100, uptime: 100)
        #expect(detector.update(continuous: 110.5, uptime: 110) == nil)
    }

    @Test func describesDurations() {
        #expect(SleepDetector.describe(8400) == "2h 20m")
        #expect(SleepDetector.describe(125) == "2m 5s")
        #expect(SleepDetector.describe(4) == "4s")
    }
}
