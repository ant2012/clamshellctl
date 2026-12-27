import Foundation

/// Reduces macOS log output to what a bug report needs. Builds each line from known parts instead
/// of removing unwanted ones, so app and process names can't slip through.
public enum ReportFormat {
    /// Keeps the time, error marker and message of each `log show --style compact` line.
    public static func daemonEvents(_ output: String) -> [String] {
        output.split(separator: "\n").compactMap { line in
            guard let match = line.wholeMatch(
                of: #/(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\.\d+ +(\w+) +.*?\[com\.clamshellctl:\w+\] (.*)/#
            ) else { return nil }
            let marker = match.2 == "E" || match.2 == "F" ? "ERROR " : ""
            return "\(match.1)  \(marker)\(match.3)"
        }
    }

    /// Keeps sleep and wake entries of `pmset -g log` from `start` on, with the sleep reason and
    /// power source only.
    public static func sleepHistory(_ output: String, since start: Date) -> [String] {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd HH:mm:ss Z"

        // The log can have tens of thousands of lines, so skip most of them before the regex.
        let types = ["Sleep", "Wake", "DarkWake"].map { Array($0.utf8) }
        let typeOffset = "2026-12-27 14:12:49 +0100 ".utf8.count

        return output.utf8.split(separator: UInt8(ascii: "\n")).compactMap { bytes in
            let entry = bytes.dropFirst(typeOffset)
            guard types.contains(where: { entry.starts(with: $0) }) else { return nil }
            let line = Substring(bytes)
            guard let match = line.wholeMatch(
                of: #/(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) ([+-]\d{4}) (Sleep|Wake|DarkWake)(?=\t| {2})\s+(\S.*)/#
            ), let date = parser.date(from: "\(match.1) \(match.2)"), date >= start else { return nil }

            var parts = ["\(match.1)  \(match.3)"]
            if match.3 == "Sleep", let reason = match.4.firstMatch(of: #/due to '([A-Za-z ]+?)(?: pid|[^A-Za-z ])/#) {
                parts.append("(\(reason.1))")
            }
            if let power = match.4.firstMatch(of: #/(?i)using (ac|batt)/#) {
                parts.append(power.1.lowercased() == "ac" ? "on AC" : "on battery")
            }
            return parts.joined(separator: " ")
        }
    }
}
