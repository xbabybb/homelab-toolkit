# windows

Scripts for Windows boxes managed from Linux over OpenSSH Server.

## win-ps.sh

Run PowerShell on a Windows host from Linux without quoting hell. The script
is base64-encoded as UTF-16LE and passed with `-EncodedCommand`, so quotes,
`$`, pipes and non-ASCII text survive.

```sh
win-ps.sh win-box script.ps1        # run a file
cat script.ps1 | win-ps.sh win-box   # run stdin
```

```powershell
hostname; "中文测试 $((6*7))"   # prints fine
```

A preamble silences the progress bar and forces UTF-8 output. If the key user is
a member of Administrators, the SSH session is already elevated.

## qb-autostart.ps1

Start qBittorrent at logon, but only when the network is actually usable.

- The adapter first gets a DHCPv6 address **without** a default route; the
  SLAAC address and route arrive minutes later (measured: 7 minutes). qBittorrent
  bound to "all IPv6 addresses" in that window fails every tracker with "The
  requested address is not valid in its context".
- If the WebUI is bound to a second adapter's address (Tailscale, ZeroTier) and
  that adapter is not up at launch, the WebUI never re-binds.

Edit the three variables at the top (`$exe`, `$waitV6`, `$fixedAddr`), then:

```
schtasks /Create /TN "qBittorrent autostart" /SC ONLOGON /DELAY 0000:20 /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\path\qb-autostart.ps1"
```

Use a task that runs only when the user is logged on, so qBittorrent lands in
the desktop session. It waits up to 15 minutes, writes `qb-autostart.log` next
to itself and exits immediately if qBittorrent is already running.
