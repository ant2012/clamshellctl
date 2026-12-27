import Foundation
import Testing
@testable import ClamshellCore

@Suite struct ReportFormatTests {
    @Test func keepsTimeAndMessageOfDaemonEvents() {
        let output = """
            Timestamp               Ty Process[PID:TID]
            2026-12-27 14:10:48.076 Df clamshellctl[51918:1e5203] [com.clamshellctl:daemon] power: AC
            2026-12-27 14:11:00.500 E  clamshellctl[51918:1e5203] [com.clamshellctl:daemon] pmset failed
            """
        #expect(ReportFormat.daemonEvents(output) == [
            "2026-12-27 14:10:48  power: AC",
            "2026-12-27 14:11:00  ERROR pmset failed",
        ])
    }

    @Test func keepsOnlySleepAndWakeWithoutNames() throws {
        let output = """
            2026-12-26 10:00:00 +0100 Sleep               \tEntering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using AC (Charge:90%) 18 secs
            2026-12-27 14:12:40 +0100 Assertions          \tPID 473(Google Chrome) Created NoDisplaySleepAssertion "Video" Using AC
            2026-12-27 14:12:49 +0100 Sleep               \tEntering Sleep state due to 'Software Sleep pid=99':TCPKeepAlive=active Using Batt (Charge:100%) 18 secs
            2026-12-27 14:12:51 +0100 Wake Requests       \t[process=dasd request=SleepService info="com.example.app"]
            2026-12-27 14:12:55 +0100 DarkWake            \tDarkWake from Deep Idle [CDNP] : due to SecretApp Using AC (Charge:100%)
            2026-12-27 14:13:07 +0100 Wake                \tWake from Deep Idle [CDNVA] : due to lid SecretApp Using BATT (Charge:100%)
            Sleep/Wakes since boot at 2026-12-25 12:35:04 +0100 :45
            """
        let start = try Date("2026-12-27T00:00:00Z", strategy: .iso8601)
        #expect(ReportFormat.sleepHistory(output, since: start) == [
            "2026-12-27 14:12:49  Sleep (Software Sleep) on battery",
            "2026-12-27 14:12:55  DarkWake on AC",
            "2026-12-27 14:13:07  Wake on battery",
        ])
    }
}
