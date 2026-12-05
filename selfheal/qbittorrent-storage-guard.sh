#!/usr/bin/env bash
# Keep qBittorrent (in Docker) from starting before its storage is mounted.
#
# Why: if the data directory is a network mount (NFS/SMB) that arrives after
# Docker, qBittorrent starts on an empty mount point, marks every torrent
# "missingFiles" and starts error loops. Once that happens it does not recover
# by itself. This guard holds the container back until the mount is really
# there, then rechecks anything that got marked in the meantime.
#
# Wire it up as a systemd drop-in for docker.service (so nothing else can
# start the container first), e.g. /etc/systemd/system/docker.service.d/wait-nfs.conf:
#
#   [Unit]
#   RequiresMountsFor=/mnt/qBittorrent
#   After=network-online.target remote-fs.target
#   [Service]
#   ExecStartPre=/usr/local/bin/qbittorrent-storage-guard.sh
#
# Configuration (environment or /etc/default/qbittorrent-storage-guard):
#   QB_MOUNT      mount point to wait for        (default /mnt/qBittorrent)
#   QB_CONTAINER  container name or Compose name (required if it does not contain "qbittorrent")
#   QB_URL        WebUI base URL                 (default http://127.0.0.1:8080)
#   QB_WAIT_SECS  how long to wait for the mount (default 300)
set -u
[ -r /etc/default/qbittorrent-storage-guard ] && . /etc/default/qbittorrent-storage-guard
MOUNT="${QB_MOUNT:-/mnt/qBittorrent}"
URL="${QB_URL:-http://127.0.0.1:8080}"
WAIT="${QB_WAIT_SECS:-300}"
C="${QB_CONTAINER:-$(docker ps -a --format '{{.Names}}' 2>/dev/null | grep -i qbittorrent | head -1)}"
log() { echo "[qbittorrent-storage-guard] $*"; logger -t qbittorrent-storage-guard "$*"; }

[ -n "$C" ] || { log "no container found, set QB_CONTAINER"; exit 0; }

if mountpoint -q "$MOUNT"; then
  log "$MOUNT is mounted, nothing to hold"
  exit 0
fi

log "$MOUNT is not mounted, holding container $C"
docker stop "$C" >/dev/null 2>&1

# Trigger automount and wait for the real mount
deadline=$(( $(date +%s) + WAIT )); i=0
until mountpoint -q "$MOUNT" || [ $(date +%s) -ge $deadline ]; do
  ls "$MOUNT"/ >/dev/null 2>&1; sleep 2; i=$((i+1))
done

if ! mountpoint -q "$MOUNT"; then
  log "ERROR: $MOUNT still not mounted after ${WAIT}s, $C left stopped"
  exit 1
fi

log "$MOUNT mounted after $((i*2))s, starting $C"
docker start "$C" >/dev/null 2>&1
sleep 20   # let libtorrent load the resume data and mark what is missing

# Recheck whatever was marked while the mount was late. A recheck on present
# data returns it to seeding; nothing is downloaded or deleted.
# Requires a WebUI session that can reach the API without login (localhost
# bypass) or set QB_COOKIE to a valid SID cookie value.
COOKIE="${QB_COOKIE:-}"
recheck() {
  H="$1"
  for ep in recheck start; do
    if [ -n "$COOKIE" ]; then
      curl -s -o /dev/null -m 30 -b "$COOKIE" -X POST -d "hashes=$H" "$URL/api/v2/torrents/$ep"
    else
      curl -s -o /dev/null -m 30 -X POST -d "hashes=$H" "$URL/api/v2/torrents/$ep"
    fi
  done
}
BAD=$(curl -s -m 15 ${COOKIE:+-b "$COOKIE"} "$URL/api/v2/torrents/info" 2>/dev/null \
      | python3 -c "import sys,json; print('|'.join(t['hash'] for t in json.load(sys.stdin) if t['state'] in ('missingFiles','error')))" 2>/dev/null)
if [ -n "$BAD" ]; then recheck "$BAD"; log "rechecked $(echo "$BAD" | tr '|' '\n' | wc -l) torrent(s)"; fi
exit 0
