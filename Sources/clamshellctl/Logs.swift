import ClamshellCore
import Foundation

enum Logs {
    /// Replaces this process with macOS's log tool.
    static func show(follow: Bool) throws -> Never {
        let command = follow ? ["stream"] : ["show", "--last", "24h"]
        let arguments = ["log"] + command + ["--style", "compact", "--predicate", "subsystem == \"\(Service.subsystem)\""]
        var pointers: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) }
        pointers.append(nil)
        execv("/usr/bin/log", pointers)
        throw ControlError("can't run /usr/bin/log: \(String(cString: strerror(errno)))")
    }
}
