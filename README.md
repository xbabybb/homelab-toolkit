# homelab-toolkit

Small scripts I use every day on my own homelab: a dozen Linux and Windows
machines (VPS, a NAS, an ARM64 laptop, a seedbox) plus a few Docker services.
Everything here is run from cron, systemd or Task Scheduler and has been in
production for weeks or months. Nothing is a demo.

The common thread: **a process being alive is not proof that it works.** Each
tool checks a real outcome (an established connection, a mounted filesystem,
an actual ban in the fail2ban database) and repairs or proves it.

## Contents

| Directory | What it does |
|---|---|
| [`fail2ban/`](fail2ban/) | Escalating bans for fail2ban (24h, then doubling up to 365d), a script to apply it safely, and a script that proves the escalation by exercising the real code path |
| [`selfheal/`](selfheal/) | `beszel-agent-guard.sh`: restarts a monitoring agent that is running but disconnected from its hub. `qbittorrent-storage-guard.sh`: holds qBittorrent back until its network storage is mounted |
| [`qbittorrent/`](qbittorrent/) | `qb-speed-monitor.py`: one CSV line per minute with upload/download speed, to tell "ISP is throttling" from "nobody is downloading" |
| [`windows/`](windows/) | `win-ps.sh`: run PowerShell on a Windows host over SSH without quoting problems. `qb-autostart.ps1`: start qBittorrent only after IPv6 is really ready |

## Highlights

### fail2ban escalation that actually escalates
Turning on `bantime.increment` is not enough. Two defaults silently defeat it:

- `dbpurgeage` is 1 day by default, so an IP that comes back tomorrow is a
  first-time offender again. In production every record had `bancount = 1`.
- There is no way to make the Nth offence permanent by formula. Any computed
  negative duration is treated as "already expired" and the IP is **not**
  banned at all. Only a duration of exactly `-1` counts as permanent.

`f2b-increment.sh` applies the working setup (cap at 365d instead of "permanent",
5-year record retention), self-tests the config and rolls back on failure.
`f2b-verify.sh` does not trust the effective values: it creates a temporary jail,
triggers a real ban, moves the ban time back in the database to simulate expiry,
offends again, and expects 24h → 48h → 96h → 192h → 384h → 8760h. Then it
removes every trace.

### Guard scripts that check the outcome
- The Beszel agent can boot before the network, fail its first dial and then sit
  there forever without retrying. The hub showed the machine down for 80 minutes
  while the process was "active". The guard looks for an ESTABLISHED connection
  to the hub and restarts only when it is missing. Reconnecting takes 2 seconds,
  so a false positive costs nothing.
- qBittorrent on a network mount: if the mount arrives after Docker, every
  torrent is marked `missingFiles` and it never recovers. The guard holds the
  container, waits for the mount, starts it and rechecks what was marked.

### Windows: wait for the network that matters
After a reboot a Windows adapter gets a DHCPv6 address without a default route
first; the SLAAC address and route arrive minutes later (measured: 7 minutes).
qBittorrent bound to "all IPv6 addresses" in that window fails every tracker
with "The requested address is not valid in its context". `qb-autostart.ps1`
waits for a real default v6 route plus a SLAAC address, and for a second
adapter's fixed address if the WebUI is bound to it, then launches.

## Usage

Each script documents its configuration in the header comment. Nothing has
hard-coded hosts, users or passwords: settings come from the environment or
`/etc/default/<name>`. See the per-directory README for wiring (cron lines,
systemd drop-ins, scheduled tasks).

## Compatibility

Tested on Debian/Ubuntu with fail2ban 1.1.0 and 0.10.x, systemd, Docker
(compose-managed containers), qBittorrent 4.x/5.x WebUI API, Windows 10/11 with
OpenSSH Server.

## License

MIT
