# Test status

As of 27 December 2026. Manual tests ran on one MacBook with an M2 Pro and macOS 27.3.1.

## Tested

| What | How | Result |
|---|---|---|
| Decisions, sleep detection, running commands and report filtering | 19 unit tests, also run in CI | Pass |
| Stays awake with the lid closed on AC | Test script without the daemon, 3 minutes with a log entry every 5 seconds | No gaps |
| Same, with the daemon | Lid closed for 13 minutes | No sleep in the daemon's log or the macOS power log |
| Built-in display turns off | Watched the screen, without the daemon | Lit until `displaysleepnow` ran, then dark |
| Same, with the daemon | macOS power log | Off 1 second after the lid closed |
| Unplug with the lid closed | Daemon log and macOS power log | Asleep 5 seconds after unplugging |
| Plug in and unplug with the lid open | Daemon log | Sleep blocked and allowed within a second |
| Daemon crash on AC, lid open | `kill -9` | Restarted in under a second with the correct state |
| Restarting the Mac on AC | `status`, process start time and daemon log | Daemon started 7 seconds after boot, sleep blocked |
| First install | `enable` on a Mac without earlier files | Daemon running, files owned by root |
| Install with Homebrew | `brew install ant2012/tap/clamshellctl`, `brew test`, `brew audit` | Pass |
| `enable` over an existing installation | Homebrew version over an earlier source build | Executable replaced, new daemon running |
| Switching between Homebrew and source installs | `enable` from each in turn | Daemon runs the new copy, and only one `clamshellctl` link is left |
| `disable` on AC, lid open | Run twice, then `enable` | Daemon stopped and removed from startup, sleep allowed, `enable` works again |
| `report` | Run by hand, output searched for app, user and host names | About 7 seconds, no names found |
| `status`, `logs` and command errors | Run by hand | Work as designed |

## Not tested

| What | Expected |
|---|---|
| Lid closed on AC for 30 minutes or more, with SSH and a running job | Both continue, and `logs` shows no sleep |
| Closing the lid on AC after `disable` | The Mac sleeps |
| Unplug with the lid open, then close it | The Mac sleeps |
| Daemon crash, then unplug with the lid closed | The Mac sleeps within 30 seconds |
| External display with the lid closed on AC | The external display stays on |
| `logs -f` with live events | Events appear as they happen (only starting it was tested) |
| Other Mac models and macOS versions | Unknown |

CI runs on virtual machines, so it can't test the lid, battery or real sleep.
