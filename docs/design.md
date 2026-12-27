# clamshellctl design

`clamshellctl` keeps a MacBook fully running with its lid closed while it is on AC power, with no external display, keyboard or mouse. On battery, the Mac sleeps normally.

It is a command-line tool with a background daemon that starts at boot. There is no GUI.

**Target:** Apple Silicon, macOS 27.

**Status:** implemented and running on an M2 Pro with macOS 27.3.1. The [checks](#feasibility-checks) passed there, except that no external display was tested.

## Behavior

| Power | Lid | Result |
|---|---|---|
| AC | Open or closed | The Mac stays awake |
| AC | Closed, no external display | The Mac stays awake and the built-in display turns off |
| Battery | Open | Normal macOS behavior |
| Battery | Closed | The Mac sleeps, including when it is unplugged with the lid already closed |
| Unknown | Any | Normal macOS behavior |

While the tool is enabled and on AC, all system sleep is blocked, including idle sleep and **Apple menu > Sleep**. macOS has no supported setting that blocks only lid-close sleep.

## Commands

| Command | Root | Action |
|---|---|---|
| `clamshellctl enable` | Yes | Installs and starts the daemon, now and at every boot |
| `clamshellctl disable` | Yes | Stops the daemon, removes it from startup and restores normal sleep |
| `clamshellctl status` | No | Shows whether the daemon is running, the power source, the lid state and whether sleep is blocked |
| `clamshellctl logs` | No | Shows events from the last 24 hours |
| `clamshellctl logs -f` | No | Shows events as they happen, until interrupted |
| `clamshellctl report` | No | Prints details for a bug report |
| `clamshellctl --version` | No | Shows the version |

`logs` and the daemon events in `report` need an administrator account, because macOS limits access to the system log.

Commands exit with 0 on success and 1 on failure, with the reason on stderr. `enable` and `disable` are safe to repeat.

## Mechanism

The daemon runs `/usr/bin/pmset -a disablesleep 1` to block sleep and `0` to allow it. This sets the system-wide `SleepDisabled` flag and requires root.

`disablesleep` is not documented in the `pmset` manual, so a macOS update could change it. The daemon therefore checks the result of every write.

Alternatives rejected:

- **`PreventUserIdleSystemSleep` assertion:** it blocks idle sleep only, not lid-close sleep.
- **Private IOKit calls to set the flag:** they avoid starting a process, but add a dependency on private symbols.
- **HDMI dummy plug and USB input emulator:** they need extra hardware.

## Architecture

```mermaid
flowchart LR
    user([User]) --> cli[clamshellctl CLI]
    cli -->|enable, disable| launchd
    launchd -->|starts at boot, restarts on crash| daemon[clamshellctl daemon, root]
    iokit[IOKit: power source, lid, SleepDisabled] -->|events and state| daemon
    iokit -->|state| cli
    daemon -->|disablesleep, sleepnow, displaysleepnow| pmset
    pmset --> kernel[macOS power management]
    kernel --> iokit
```

The CLI and the daemon are one Swift executable. `launchd` runs it with an internal `daemon` argument.

There is no configuration file or IPC. The presence of the launchd job means "enabled", and `status` reads the live state from launchd and IOKit.

### Installed files

| Path | Purpose |
|---|---|
| `/Library/PrivilegedHelperTools/clamshellctl` | The executable, owned by `root:wheel`, mode 755 |
| `/usr/local/bin/clamshellctl` | Symlink to the executable, for source installs only |
| `/Library/LaunchDaemons/com.clamshellctl.daemon.plist` | launchd job with `RunAtLoad` and `KeepAlive` |

The daemon must not run from the build folder or the Homebrew prefix. Both are writable by the user, so any process running as that user could replace the executable and gain root.

Homebrew installs use Homebrew's own link instead, and `enable` removes the symlink above if an earlier install left it. With two links, the older copy could come first on the `PATH`, and running `enable` after an upgrade would reinstall the old version.

`disable` removes the plist and keeps the executable and symlink, so `enable` can be run again.

### Reading state

| State | Source |
|---|---|
| Power source | `IOPSGetProvidingPowerSourceType` |
| Lid closed | `AppleClamshellState` on `IOPMrootDomain` |
| Lid close would normally cause sleep | `AppleClamshellCausesSleep` on `IOPMrootDomain` |
| Sleep blocked | `SleepDisabled` on `IOPMrootDomain` |

`SleepDisabled` is not read from `pmset -g`, because macOS 27 can omit it from that output.

## Daemon logic

The daemon re-evaluates the full state at startup, on each power-source or lid event, and every 10 seconds in case an event was missed.

```mermaid
flowchart TD
    start[Startup, event or 10 s timer] --> ac{On AC?}
    ac -->|Yes| block[Set SleepDisabled = 1]
    block --> lidac{Lid closed and would normally cause sleep?}
    lidac -->|Yes| display[Turn display off once per lid close]
    lidac -->|No| done[Wait]
    display --> done
    ac -->|No or unknown| allow[Set SleepDisabled = 0]
    allow --> lidbat{On battery, lid closed, sleep pending?}
    lidbat -->|Yes| sleep[Recheck after 5 s, then sleep]
    lidbat -->|No| done
    sleep --> done
```

- **Writes:** the daemon writes the flag only when it differs from the wanted value. It then polls IOKit for up to 2 seconds to confirm the change. If the change isn't confirmed, it logs an error and tries again on the next pass.
- **Sleep after unplugging:** macOS does not re-evaluate a lid that is already closed when the flag is cleared, so the daemon runs `pmset sleepnow`. Sleep becomes pending when the daemon starts or clears the flag. It stops being pending when `sleepnow` succeeds, the lid opens or AC returns. This keeps the daemon from interrupting later background wakes.
- **External display:** when macOS is already in its own closed-lid mode, `AppleClamshellCausesSleep` should be false. The daemon then leaves the display alone.
- **Display off:** the daemon waits 1 second after the lid closes, then runs `pmset displaysleepnow`.
- **Sleep detection:** on each pass, the daemon compares `CLOCK_MONOTONIC_RAW`, which keeps counting during sleep, with `CLOCK_UPTIME_RAW`, which does not. If the difference between them has grown by 1 second or more since the last pass, the Mac slept for that long.

## Failure handling

| Failure | Handling |
|---|---|
| Daemon is stopped | It clears the flag on `SIGTERM` or `SIGINT` before exiting |
| Daemon crashes | launchd restarts it, and the startup pass corrects the flag |
| Mac restarts or loses power | The daemon starts at boot and corrects the flag |
| Power source can't be read | The daemon allows sleep |
| `disable` can't confirm that the flag is cleared | It exits with 1 and prints the recovery command |

If the daemon is removed by hand, the flag may stay set. This restores normal sleep:

```bash
sudo pmset -a disablesleep 0
```

While enabled, the daemon owns `SleepDisabled`. Other tools that change it, such as LidAwake or Amphetamine, should not be used at the same time.

## Monitoring

`status` shows the current state. `logs` shows what happened, including while the lid was closed.

The daemon writes to the macOS unified log under the subsystem `com.clamshellctl`, so there are no log files to manage or rotate. `logs` runs `/usr/bin/log show --last 24h`, and `logs -f` runs `/usr/bin/log stream`, both filtered to that subsystem.

The daemon logs changes only, not every pass:

| Event | Level |
|---|---|
| Daemon started or stopped | Default |
| Power source changed | Default |
| Lid opened or closed | Default |
| Sleep blocked or allowed | Default |
| Display off or sleep requested | Default |
| Mac woke, with the time spent asleep | Default |
| Mac slept while sleep was blocked | Error |
| A `pmset` call failed or its change wasn't confirmed | Error |

The default level is used instead of info because macOS does not normally save info messages to disk.

Example:

```text
14:02:11  power: AC
14:02:11  sleep blocked
14:05:40  lid closed
14:05:41  display off requested
15:10:03  power: battery
15:10:03  sleep allowed
15:10:08  sleep requested: lid closed on battery
17:30:12  woke after 2h 20m asleep
```

The error "slept while sleep was blocked" means the tool failed at its main job. The daemon logs it when the Mac slept and the previous pass had confirmed that sleep was blocked.

### Bug reports

clamshellctl has no telemetry or crash reporting service, because a root daemon should not send data over the network. Users run `report`, read it and paste it into the GitHub issue form themselves.

`report` prints:

- the clamshellctl version, and the version of the daemon's own copy
- the macOS version, Mac model and chip
- the current status and the number of crash reports macOS has saved
- daemon events from the last 24 hours
- sleep and wake entries from `pmset -g log` for the last 24 hours, to compare with the daemon's events

The macOS log can contain app names. `report` builds each line from the time, event type, sleep reason and power source only, so names are never copied.

## Code layout

```text
Package.swift
Sources/
  ClamshellCore/
    Policy.swift          Decisions only, no system calls
    SystemState.swift     IOKit reads
    PowerControl.swift    pmset calls and confirmation
    SleepDetector.swift   Clock comparison
    ReportFormat.swift    Log filtering for bug reports
  clamshellctl/
    main.swift            Command parsing
    Daemon.swift          Events, timer and signals
    Installer.swift       Files and launchd job
    Logs.swift            log show and log stream
    Report.swift          Bug report contents
Tests/
  ClamshellCoreTests/
    PolicyTests.swift
    SleepDetectorTests.swift
    CommandTests.swift
    ReportFormatTests.swift
```

`Policy` takes the current state and returns the actions to run, so every row in the behavior table can be unit tested without changing the Mac's settings.

## Feasibility checks

Run these on the target Mac, on AC power with nothing else connected. Start with `sudo pmset -a disablesleep 1` and finish with `sudo pmset -a disablesleep 0`.

| Check | Needed result | If it fails | Result on 27 December 2026 |
|---|---|---|---|
| Log the time every 5 seconds and close the lid for 2 minutes | No gaps in the log | The software-only approach does not work | Passed |
| Run `pmset displaysleepnow` with the lid closed, over SSH or from a script | The built-in display turns off | The display needs another method, such as setting the backlight to 0 | Passed: lit until the command ran, then dark |
| Read `AppleClamshellCausesSleep` with and without an external display | Yes without a display, No with one | External displays need to be detected another way | Yes without a display; not tested with one |
| Unplug with the lid closed, clear the flag, then run `pmset sleepnow` over SSH | The Mac sleeps | Sleep after unplugging needs another method | Passed with the daemon: asleep 5 seconds after unplugging |

The display check was needed because existing tools disagree: one relies on putting the display to sleep, while another reports that this has no effect when `SleepDisabled` is set.

## Testing

[Test status](testing.md) lists what has been tested on a real Mac and what has not.

## Prior art

The design draws on the source code of these projects:

- [kafeifei/LidAwake](https://github.com/kafeifei/LidAwake): AC-only policy, periodic re-evaluation and sleep after unplugging.
- [TurboKach/LidAwake](https://github.com/TurboKach/LidAwake): the missing `SleepDisabled` value on macOS 27 and confirmation of writes.
- [richardlinq/lidawake](https://github.com/richardlinq/lidawake): display behavior while sleep is blocked.
