import ClamshellCore
import Foundation

enum Service {
    static let subsystem = "com.clamshellctl"
    static let label = "com.clamshellctl.daemon"
    static let target = "system/\(label)"
    static let toolsDirectory = "/Library/PrivilegedHelperTools"
    static let executable = "\(toolsDirectory)/clamshellctl"
    static let link = "/usr/local/bin/clamshellctl"
    static let plist = "/Library/LaunchDaemons/\(label).plist"

    struct Status {
        var loaded: Bool
        var pid: Int32?
    }

    static func status() throws -> Status {
        let result = try launchctl(["print", target])
        guard result.status == 0 else { return Status(loaded: false) }
        let pid = result.output.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("pid = ") }
            .flatMap { Int32($0.dropFirst("pid = ".count)) }
        return Status(loaded: true, pid: pid)
    }

    static func launchctl(_ arguments: [String]) throws -> Command.Result {
        try Command.run("/bin/launchctl", arguments, timeout: 30)
    }
}

enum Installer {
    private static let files = FileManager.default

    static func enable() throws {
        guard let source = Bundle.main.executableURL?.resolvingSymlinksInPath().path else {
            throw ControlError("can't find the clamshellctl executable")
        }
        // Homebrew has its own link. A second one could come first on the PATH, and `enable` would
        // then reinstall the old version after an upgrade.
        let fromHomebrew = source.contains("/Cellar/")

        if !fromHomebrew { try checkLink() }
        try installExecutable(from: source)
        if fromHomebrew { try removeLink() } else { try installLink() }
        try installPlist()

        try unload()
        _ = try Service.launchctl(["enable", Service.target])
        let result = try Service.launchctl(["bootstrap", "system", Service.plist])
        guard result.status == 0 else {
            throw ControlError("launchd did not start the daemon: \(result.output)")
        }

        let working = try wait(seconds: 10) {
            guard try Service.status().pid != nil else { return false }
            let state = SystemState.current()
            return state.sleepBlocked == (state.power == .ac)
        }
        guard working else {
            throw ControlError("the daemon was installed but isn't working, see: clamshellctl logs")
        }
    }

    static func disable() throws {
        // Removed first, so the daemon can't return at the next boot if a later step fails.
        if files.fileExists(atPath: Service.plist) {
            try files.removeItem(atPath: Service.plist)
        }
        try unload()
        if SystemState.readSleepBlocked() != false {
            do {
                try PowerControl.setSleepBlocked(false)
            } catch {
                throw ControlError("\(error)\nTo restore normal sleep, run: sudo pmset -a disablesleep 0")
            }
        }
    }

    // MARK: Steps

    private static func unload() throws {
        guard try Service.status().loaded else { return }
        let result = try Service.launchctl(["bootout", Service.target])
        guard try wait(seconds: 25, until: { try !Service.status().loaded }) else {
            throw ControlError("launchd did not stop the daemon: \(result.output)")
        }
    }

    private static func installExecutable(from source: String) throws {
        try createDirectory(Service.toolsDirectory)
        try requireRootOnly(Service.toolsDirectory)
        guard source != Service.executable else { return }

        let temporary = Service.executable + ".new"
        try? files.removeItem(atPath: temporary)
        try files.copyItem(atPath: source, toPath: temporary)
        try makeRootOwned(temporary, mode: 0o755)
        guard rename(temporary, Service.executable) == 0 else {
            throw ControlError("can't install \(Service.executable): \(String(cString: strerror(errno)))")
        }
    }

    /// Refuses to replace something at the link path that isn't ours.
    private static func checkLink() throws {
        guard (try? files.attributesOfItem(atPath: Service.link)) != nil else { return }
        guard (try? files.destinationOfSymbolicLink(atPath: Service.link)) == Service.executable else {
            throw ControlError("\(Service.link) already exists and isn't a link to \(Service.executable)")
        }
    }

    private static func installLink() throws {
        guard (try? files.destinationOfSymbolicLink(atPath: Service.link)) == nil else { return }
        try createDirectory((Service.link as NSString).deletingLastPathComponent)
        try files.createSymbolicLink(atPath: Service.link, withDestinationPath: Service.executable)
    }

    private static func removeLink() throws {
        guard (try? files.destinationOfSymbolicLink(atPath: Service.link)) == Service.executable else { return }
        try files.removeItem(atPath: Service.link)
    }

    private static func installPlist() throws {
        let job: [String: Any] = [
            "Label": Service.label,
            "ProgramArguments": [Service.executable, "daemon"],
            "RunAtLoad": true,
            "KeepAlive": true,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: Service.plist), options: .atomic)
        try makeRootOwned(Service.plist, mode: 0o644)
    }

    // MARK: Helpers

    private static func createDirectory(_ path: String) throws {
        guard !files.fileExists(atPath: path) else { return }
        try files.createDirectory(atPath: path, withIntermediateDirectories: true)
        try makeRootOwned(path, mode: 0o755)
    }

    private static func makeRootOwned(_ path: String, mode: mode_t) throws {
        guard chown(path, 0, 0) == 0, chmod(path, mode) == 0 else {
            throw ControlError("can't set permissions on \(path): \(String(cString: strerror(errno)))")
        }
    }

    /// The daemon runs as root, so nobody else may be able to replace its executable.
    private static func requireRootOnly(_ path: String) throws {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == 0, info.st_mode & (S_IWGRP | S_IWOTH) == 0 else {
            throw ControlError("\(path) must be a folder that only root can write to")
        }
    }

    private static func wait(seconds: TimeInterval, until condition: () throws -> Bool) throws -> Bool {
        let deadline = Clock.uptime() + seconds
        while try !condition() {
            guard Clock.uptime() < deadline else { return false }
            usleep(200_000)
        }
        return true
    }
}
