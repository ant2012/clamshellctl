import ClamshellCore
import Foundation

/// Must match the release tag. The Homebrew formula's test checks it.
let version = "0.2.0"

let usage = """
    Keeps a MacBook running with its lid closed while it is on AC power.

    Usage:
      sudo clamshellctl enable     Start the daemon, now and at every boot
      sudo clamshellctl disable    Stop the daemon and restore normal sleep
      clamshellctl status          Show the current state
      clamshellctl logs [-f]       Show events from the last 24 hours, or follow new ones
      clamshellctl report          Print details for a bug report, without sending anything
      clamshellctl --version       Show the version
    """

func requireRoot(_ command: String) throws {
    guard geteuid() == 0 else {
        throw ControlError("this needs root, run: sudo clamshellctl \(command)")
    }
}

func statusLines() throws -> [String] {
    let service = try Service.status()
    let state = SystemState.current()
    let daemon = switch (service.loaded, service.pid) {
    case (true, let pid?): "running (pid \(pid))"
    case (true, nil): "enabled, but not running"
    default: "disabled"
    }
    return [
        "Daemon:  \(daemon)",
        "Power:   \(state.power.rawValue)",
        "Lid:     \(describeLid(state.lidClosed))",
        "Sleep:   \(state.sleepBlocked.map { $0 ? "blocked" : "allowed" } ?? "unknown")",
    ]
}

func printStatus() throws {
    print(try statusLines().joined(separator: "\n"))
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    switch arguments {
    case ["enable"]:
        try requireRoot("enable")
        try Installer.enable()
        print("Enabled.")
        try printStatus()
    case ["disable"]:
        try requireRoot("disable")
        try Installer.disable()
        print("Disabled. Normal sleep is restored.")
    case ["status"]:
        try printStatus()
    case ["logs"]:
        try Logs.show(follow: false)
    case ["logs", "-f"]:
        try Logs.show(follow: true)
    case ["report"]:
        try Report.run()
    case ["--version"]:
        print(version)
    case ["daemon"]:
        try requireRoot("daemon")
        Daemon().run()
    case ["help"], ["-h"], ["--help"]:
        print(usage)
    default:
        throw ControlError(arguments.isEmpty ? usage : "unknown command: \(arguments.joined(separator: " "))\n\n\(usage)")
    }
} catch {
    FileHandle.standardError.write(Data("clamshellctl: \(error)\n".utf8))
    exit(1)
}
