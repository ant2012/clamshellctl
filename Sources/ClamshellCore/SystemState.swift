import Foundation
import IOKit
import IOKit.ps

extension SystemState {
    public static func current() -> SystemState {
        SystemState(
            power: readPowerSource(),
            lidClosed: rootDomainFlag("AppleClamshellState"),
            lidCloseCausesSleep: rootDomainFlag("AppleClamshellCausesSleep"),
            sleepBlocked: readSleepBlocked()
        )
    }

    /// Read from IOKit because macOS 27 can omit SleepDisabled from `pmset -g`.
    public static func readSleepBlocked() -> Bool? {
        rootDomainFlag("SleepDisabled")
    }

    private static func readPowerSource() -> PowerSource {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? else {
            return .unknown
        }
        switch type {
        case kIOPSACPowerValue: return .ac
        case kIOPSBatteryPowerValue: return .battery
        default: return .unknown
        }
    }

    private static func rootDomainFlag(_ key: String) -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }
}
