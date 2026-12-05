# qbittorrent

## qb-speed-monitor.py

Answers "is my upload being cut by the ISP, or is nobody downloading?" with a
timeline instead of a feeling. One CSV line per run:

```
time,upload KB/s,download KB/s,torrents uploading,torrents downloading,connection status,<STATUS_CMD>,total torrents
2026-12-05 17:13,22,2670,7,3,connected,STOPPED,59
```

```sh
# cron, every minute. The password stays out of the script and out of the repo:
# put the variables in a file only root can read, or inline in root's crontab.
* * * * * . /etc/default/qb-speed-monitor && python3 /opt/homelab-toolkit/qbittorrent/qb-speed-monitor.py
```

| Variable | Meaning | Default |
|---|---|---|
| `QB_URL` | WebUI base URL | `http://127.0.0.1:8080` |
| `QB_USER` | WebUI username | `admin` |
| `QB_PASSWORD` | WebUI password | (empty; if the WebUI bypasses auth for localhost you can leave it) |
| `MONITOR_LOG` | output CSV | `~/qb-speed.log` |
| `STATUS_CMD` | optional shell command; its last output line is appended to every row | (empty) |

`STATUS_CMD` is the interesting part: record something that might explain a
speed drop (is a VPN/TUN service running? is the machine on the right
interface?) in the same row as the speed. The log is rotated at 3 MB and keeps
the newest 30 hours.

Only the standard library is used. qBittorrent WebUI API v2 (4.x and 5.x).
