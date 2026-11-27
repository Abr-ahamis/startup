
# Neo Startup

This repository installs the Sway desktop setup and its supporting tools on
Debian-family distributions and Arch Linux. Run `./main.sh` as the target user
or `sudo ./main.sh` when system-level changes are required. Review the modules
in `lib/` before running the installer; it manages packages, user
configuration, services, security settings, and boot artwork.

## Repository recovery

Before package discovery, the installer refreshes APT metadata. If that fails,
it checks the detected Debian, Kali, Ubuntu, or Linux Mint release and adds only
missing official repository entries to
`/etc/apt/sources.list.d/neo-startup-official.sources`, using that OS's
codename and archive keyring. It then retries `apt update` once. If required
packages are still absent from the indexes, it performs the same check and
refresh before reporting them unavailable. Existing APT source files,
including third-party sources, are preserved.

For Arch, package availability/install failures trigger a check for active
`core` and `extra` repositories and a mirror. Missing repository settings are
added to `/etc/pacman.conf` and `/etc/pacman.d/mirrorlist`, with backups under
the installer's backup directory. When package indexes are missing required
packages, the installer uses `pacman -Syu` to refresh them; Arch requires a
full system upgrade with a repository refresh. This recovery is conditional,
and the installer reports it in the system summary.

Automatic source templates are limited to the named distributions and use
their signed official archive keyrings. If the release codename or keyring is
missing, the installer preserves the existing repository setup and reports the
problem instead of guessing or mixing repositories from another OS.

## Proton VPN

After required packages are installed, the installer attempts Proton VPN for
each supported profile: Debian, Ubuntu, Linux Mint, and Kali use Proton's
Debian-family repository package; Arch uses `proton-vpn-gtk-app` from Extra.
The Debian-family repository download is retried up to three times and checked
against Proton's published SHA-256 checksum before installation. If Proton's
host cannot resolve or its repository cannot refresh, the installer reports a
warning and continues; it does not overwrite DNS settings or alter resolver
services. Proton documents Debian/Ubuntu setup [here](https://protonvpn.com/support/linux-vpn-debian-ubuntu),
Kali setup [here](https://protonvpn.com/support/official-linux-vpn-kali), and
Arch setup [here](https://protonvpn.com/support/linux-vpn-arch).

## Sway status refresh

The existing i3blocks layout uses two Sway-only user services. The event
monitor listens to NetworkManager, BlueZ D-Bus, and kernel power-supply events;
it sends only the matching block signal (13, 14, or 15), suppresses repeated
same-state signals for 200 ms, and restarts failed event streams with backoff.
Network state changes invalidate the cached public IP. Interface and Wi-Fi
blocks keep a five-second fallback interval in case an event source is
unavailable.

The separate metrics service sends signal 12 to CPU, RAM, and network-speed
blocks once per second by default. Set `STARTUP_METRICS_INTERVAL=0.7` before
starting Sway to use the optional 0.7-second interval. The event monitor does
not poll; the metrics service samples only because those values require it.
Sway startup imports the current `SWAYSOCK` into the user manager and restarts
both services with that socket. They are not enabled globally and stop when
their Sway IPC stream ends.

Run the installer to deploy the scripts and units. From a Sway session, check
them with:

```sh
systemctl --user status neo-system-events.service neo-system-metrics.service
journalctl --user -u neo-system-events.service -u neo-system-metrics.service -f
systemctl --user show neo-system-events.service neo-system-metrics.service -p MemoryCurrent -p CPUUsageNSec
systemd-cgtop -m
```

To stop them for the current session, run:

```sh
systemctl --user stop neo-system-events.service neo-system-metrics.service
```

The repository's mocked tests validate event routing and listener recovery.
CPU and RAM use on the target laptop still needs to be measured after
installation; no resource figures are inferred from the script design.
Use each unit's `MemoryCurrent` for cgroup memory and `CPUUsageNSec` deltas for
CPU time; `systemd-cgtop -m` shows the live unit cgroups. Summed process RSS
can count shared libraries more than once.

## Guides
