import ClamshellCore
import Foundation

enum Logs {
    static func arguments(follow: Bool) -> [String] {
        let command = follow ? ["stream"] : ["show", "--last", "24h"]
        return command + ["--style", "compact", "--predicate", "subsystem == \"\(Service.subsystem)\""]
    }

    /// Replaces this process with macOS's log tool.
    static func show(follow: Bool) throws -> Never {
        var pointers: [UnsafeMutablePointer<CChar>?] = (["log"] + arguments(follow: follow)).map { strdup($0) }
        pointers.append(nil)
        execv("/usr/bin/log", pointers)
        throw ControlError("can't run /usr/bin/log: \(String(cString: strerror(errno)))")
    }
}
