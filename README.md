# clamshellctl

Keeps a MacBook fully running with its lid closed while it is on AC power, with no external display, keyboard or mouse. On battery, the Mac sleeps normally, even if you unplug it with the lid already closed.

It is a small command-line tool with a background daemon that starts at boot. There is no GUI.

**Requires** macOS 27 on Apple Silicon. It has been tested on one Mac so far: see [what is and isn't tested](docs/testing.md).

## Install

```bash
brew install ant2012/tap/clamshellctl
sudo clamshellctl enable
```

Homebrew builds it from source, which needs the Xcode Command Line Tools (`xcode-select --install`).

After each `brew upgrade`, run `sudo clamshellctl enable` again. The daemon runs from its own copy that only root can change, and `enable` updates that copy.

### From source

```bash
git clone https://github.com/ant2012/clamshellctl.git
cd clamshellctl
swift build -c release
sudo .build/release/clamshellctl enable
```

## Use

```text
sudo clamshellctl enable     Start the daemon, now and at every boot
sudo clamshellctl disable    Stop the daemon and restore normal sleep
clamshellctl status          Show the current state
clamshellctl logs [-f]       Show events from the last 24 hours, or follow new ones
clamshellctl report          Print details for a bug report, without sending anything
clamshellctl --version       Show the version
```

## Good to know

- While enabled and on AC, **all** sleep is blocked, including idle sleep and Apple menu > Sleep.
- The Mac keeps producing heat with the lid closed. Don't put it in a bag while it is connected to a charger or power bank.
- Don't use it together with other tools that change the same setting, such as LidAwake or Amphetamine.

## Something wrong?

[Open a bug report](https://github.com/ant2012/clamshellctl/issues/new?template=bug.yml) and paste the output of `clamshellctl report`. It covers the last 24 hours, so run it soon after the problem.

clamshellctl never sends anything by itself. The report contains your Mac model, macOS version, and when your Mac slept, woke, and had its lid or power changed. It doesn't contain app names. Issues are public, so read it before you paste it.

## Uninstall

```bash
sudo clamshellctl disable
sudo rm /Library/PrivilegedHelperTools/clamshellctl
```

Then remove the command itself:

- **Homebrew:** `brew uninstall clamshellctl`
- **From source:** `sudo rm /usr/local/bin/clamshellctl`

If the Mac still won't sleep, run `sudo pmset -a disablesleep 0`.

## How it works

The daemon turns the system-wide `SleepDisabled` flag on when AC power is connected and off when it isn't. The [design document](docs/design.md) covers the details.

## License

[MIT](LICENSE)
