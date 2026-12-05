# selfheal: guards that check the outcome, not the process

## beszel-agent-guard.sh

[Beszel](https://github.com/henrygd/beszel) monitoring agent, websocket mode.
If it starts before the network is up, the first dial fails and the process
never retries. The hub shows the machine as offline while `systemctl` says
`active`.

```sh
sudo cp beszel-agent-guard.sh /usr/local/bin/
sudo beszel-agent-guard.sh --status        # status=connected hub=<host:port>
# root crontab, every 5 minutes:
*/5 * * * * /usr/local/bin/beszel-agent-guard.sh
```

The hub address is parsed from `HUB_URL` in `/etc/beszel-agent.conf`; override
with `HUB_HOST=host:port` or `/etc/default/beszel-agent-guard`. A restart only
happens when the process is running **and** there is no ESTABLISHED connection
to the hub. If the process is not running it is left to systemd.

## qbittorrent-storage-guard.sh

qBittorrent in Docker with its data directory on NFS/SMB. When the mount
arrives after Docker, the container starts on an empty mount point and every
torrent turns `missingFiles`; it does not recover on its own.

```sh
sudo cp qbittorrent-storage-guard.sh /usr/local/bin/
sudo tee /etc/systemd/system/docker.service.d/wait-nfs.conf >/dev/null <<'EOF'
[Unit]
RequiresMountsFor=/mnt/qBittorrent
After=network-online.target remote-fs.target

[Service]
ExecStartPre=/usr/local/bin/qbittorrent-storage-guard.sh
EOF
sudo systemctl daemon-reload
```

Settings (`/etc/default/qbittorrent-storage-guard` or environment):
`QB_MOUNT`, `QB_CONTAINER`, `QB_URL` (WebUI base URL, default
`http://127.0.0.1:8080`), `QB_WAIT_SECS`, `QB_COOKIE` (SID cookie value if the
API needs a session on your setup). If the mount does not appear within the
wait the container is left stopped and the script exits 1, so the ExecStartPre
fails loudly instead of starting on an empty directory.
