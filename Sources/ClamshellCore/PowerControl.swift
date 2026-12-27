import Foundation

public struct ControlError: Error, CustomStringConvertible {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }
}

public enum Command {
    public struct Result {
        public let status: Int32
        public let output: String
    }

    /// Runs a program and returns its exit status with its combined output.
    public static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 10) throws -> Result {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        // Not waitUntilExit(), which runs the run loop and could start a second daemon pass.
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()

        // Stops a hung program, which also ends the read below.
        let watchdog = DispatchWorkItem { kill(process.processIdentifier, SIGKILL) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        exited.wait()
        watchdog.cancel()

        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return Result(status: process.terminationStatus, output: output)
    }
}

/// Changes power settings through pmset. Blocking sleep requires root.
public enum PowerControl {
    private static let confirmTimeout: TimeInterval = 2

    /// Sets the flag and waits until the kernel reports it, because pmset returns earlier.
    public static func setSleepBlocked(_ blocked: Bool) throws {
        try pmset(["-a", "disablesleep", blocked ? "1" : "0"])
        let deadline = Clock.uptime() + confirmTimeout
        while SystemState.readSleepBlocked() != blocked {
            guard Clock.uptime() < deadline else {
                throw ControlError("macOS did not confirm SleepDisabled = \(blocked ? 1 : 0)")
            }
            usleep(50_000)
        }
    }

    public static func turnDisplayOff() throws {
        try pmset(["displaysleepnow"])
    }

    public static func sleepNow() throws {
        try pmset(["sleepnow"])
    }

    private static func pmset(_ arguments: [String]) throws {
        let result = try Command.run("/usr/bin/pmset", arguments)
        guard result.status == 0 else {
            throw ControlError("pmset \(arguments.joined(separator: " ")) failed with status \(result.status): \(result.output)")
        }
    }
}
