import ClamshellCore
import Foundation

/// Prints what a bug report needs. Sends nothing.
enum Report {
    private static let maxEvents = 100

    static func run() throws {
        FileHandle.standardError.write(Data("Collecting, this can take a few seconds...\n".utf8))

        print("clamshellctl:  \(version)")
        print("Daemon copy:   \(installedVersion())")
        print("macOS:         \(ProcessInfo.processInfo.operatingSystemVersionString)")
        print("Mac:           \(sysctl("hw.model")), \(sysctl("machdep.cpu.brand_string"))")
        print("\nStatus")
        print(try statusLines().joined(separator: "\n"))
        let causesSleep = SystemState.current().lidCloseCausesSleep
        print("Lid close normally causes sleep: \(causesSleep.map { $0 ? "yes" : "no" } ?? "unknown")")
        print("Crash reports: \(crashReports())")

        printSection("Daemon events, last 24 hours") {
            let result = try Command.run("/usr/bin/log", Logs.arguments(follow: false), timeout: 60)
            guard result.status == 0 else { throw ControlError(result.output) }
            return ReportFormat.daemonEvents(result.output)
        }
        printSection("macOS sleep and wake, last 24 hours") {
            let result = try Command.run("/usr/bin/pmset", ["-g", "log"], timeout: 60)
            guard result.status == 0 else { throw ControlError("pmset failed with status \(result.status)") }
            return ReportFormat.sleepHistory(result.output, since: Date(timeIntervalSinceNow: -86_400))
        }
    }

    private static func printSection(_ title: String, _ lines: () throws -> [String]) {
        print("\n\(title)")
        do {
            let lines = try lines()
            if lines.isEmpty { print("none") }
            if lines.count > maxEvents { print("(\(lines.count - maxEvents) earlier entries left out)") }
            lines.suffix(maxEvents).forEach { print($0) }
        } catch {
            print("could not be read: \(error)")
        }
    }

    /// The daemon runs from its own copy, which stays on the old version until `enable` runs again.
    private static func installedVersion() -> String {
        guard FileManager.default.fileExists(atPath: Service.executable) else { return "not installed" }
        guard let result = try? Command.run(Service.executable, ["--version"]), result.status == 0 else {
            return "older than 0.2.0"
        }
        return result.output
    }

    private static func crashReports() -> String {
        let folders = ["/Library/Logs/DiagnosticReports", NSHomeDirectory() + "/Library/Logs/DiagnosticReports"]
        var count = 0
        for folder in folders {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { continue }
            count += names.filter { $0.hasPrefix("clamshellctl") }.count
        }
        return count == 0 ? "none found" : "\(count), see Console > Crash Reports"
    }

    private static func sysctl(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "unknown" }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }
}
