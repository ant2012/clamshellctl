import Foundation
import Testing
@testable import ClamshellCore

@Suite struct CommandTests {
    @Test func returnsStatusAndOutput() throws {
        let result = try Command.run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"])
        #expect(result.status == 3)
        #expect(result.output == "out\nerr")
    }

    @Test func stopsHungPrograms() throws {
        let start = Clock.uptime()
        let result = try Command.run("/bin/sleep", ["30"], timeout: 0.5)
        #expect(result.status == SIGKILL)
        #expect(Clock.uptime() - start < 10)
    }

    /// The daemon must not start a second pass from an event that arrives during a command.
    @Test @MainActor func doesNotRunTheRunLoop() throws {
        var fired = false
        let timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: false) { _ in fired = true }
        defer { timer.invalidate() }
        _ = try Command.run("/bin/sleep", ["0.5"])
        #expect(!fired)
    }
}
