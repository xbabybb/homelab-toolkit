# qBittorrent autostart helper: wait for the network, then launch.
#
# Two failure modes this fixes (seen on a Windows seedbox after every reboot):
#
# 1) IPv6. qBittorrent binds "all IPv6 addresses" at launch. Right after boot the
#    adapter first gets a DHCPv6 address WITHOUT a default route; the SLAAC
#    address and default route arrive minutes later (measured: 7 minutes).
#    Launch in between and every tracker fails with "The requested address is
#    not valid in its context". So wait for: a default v6 route AND a SLAAC
#    (Link/Random suffix) global address.
# 2) A second adapter with a fixed address (Tailscale, ZeroTier, ...). If the
#    WebUI is bound to that address and the adapter is not up yet at launch,
#    qBittorrent never re-binds and the WebUI stays unreachable until restart.
#    So wait until that address is present.
#
# Set the three variables below, then register it as a logon task
# (Task Scheduler, "run only when user is logged on", 20s delay):
#   schtasks /Create /TN "qBittorrent autostart" /SC ONLOGON /DELAY 0000:20 /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\path\qb-autostart.ps1"

$exe       = 'C:\Program Files\qBittorrent\qbittorrent.exe'
$waitV6    = $true          # $false if the machine is IPv4-only
$fixedAddr = ''             # address the WebUI is bound to, e.g. '100.100.10.5'; '' to skip
$timeLimitMin = 15

if (Get-Process qbittorrent -ErrorAction SilentlyContinue) { exit 0 }
$deadline = (Get-Date).AddMinutes($timeLimitMin)
$v6ready = -not $waitV6
$fixedReady = ($fixedAddr -eq '')
while ((Get-Date) -lt $deadline) {
  if (-not $v6ready) {
    $route = Get-NetRoute -AddressFamily IPv6 -DestinationPrefix '::/0' -ErrorAction SilentlyContinue |
             Where-Object { $_.InterfaceAlias -ne 'Tailscale' }
    $slaac = Get-NetIPAddress -AddressFamily IPv6 -ErrorAction SilentlyContinue |
             Where-Object { $_.IPAddress -notmatch '^(fe80|fd7a|fd|::1)' -and $_.SuffixOrigin -in 'Link','Random' -and $_.AddressState -eq 'Preferred' }
    if ($route -and $slaac) { $v6ready = $true }
  }
  if (-not $fixedReady) {
    $t = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
         Where-Object { $_.IPAddress -eq $fixedAddr -and $_.AddressState -eq 'Preferred' }
    if ($t) { $fixedReady = $true }
  }
  if ($v6ready -and $fixedReady) { break }
  Start-Sleep -Seconds 5
}
Start-Sleep -Seconds 10   # let DNS and routing settle
"$(Get-Date -Format s) v6ready=$v6ready fixedReady=$fixedReady starting qBittorrent" |
  Out-File -Append -Encoding ascii "$PSScriptRoot\qb-autostart.log"
Start-Process -FilePath $exe
