#!/usr/bin/env python3
"""Log qBittorrent upload/download speed once per run, to answer one question:
"is my upload being throttled by the ISP, or is there just nobody downloading?"

Per line: time, upload KB/s, download KB/s, torrents uploading, torrents
downloading, connection status, optional extra status, total torrents.

Run it from cron every minute and you get a timeline you can line up against
what else was happening on the line (a VPN/TUN coming up, a reboot, ...).

All settings come from the environment:
  QB_URL       WebUI base URL, e.g. http://192.168.1.10:8080
  QB_USER      WebUI username
  QB_PASSWORD  WebUI password (do not hardcode it; use a cron line like
               `QB_PASSWORD=... script.py` or an EnvironmentFile)
  MONITOR_LOG  output CSV   (default ~/qb-speed.log)
  STATUS_CMD   optional shell command whose one-line output is appended to
               every row (e.g. `sc query sing-box-daemon` run over SSH, to
               record whether a proxy was active at the time)

The log is rotated when it passes 3 MB (keeps the newest 30 hours).
Exit code 0 even when qBittorrent is unreachable; the row just says ERR.
"""
import http.cookiejar
import json
import os
import subprocess
import sys
import time
import urllib.parse
import urllib.request

QB_URL = os.environ.get('QB_URL', 'http://127.0.0.1:8080').rstrip('/')
QB_USER = os.environ.get('QB_USER', 'admin')
QB_PASSWORD = os.environ.get('QB_PASSWORD', '')
LOG = os.environ.get('MONITOR_LOG', os.path.expanduser('~/qb-speed.log'))
STATUS_CMD = os.environ.get('STATUS_CMD', '')
MAX_BYTES = 3 * 1024 * 1024


def status():
    """Run STATUS_CMD and return its last non-empty line, or '-'."""
    if not STATUS_CMD:
        return '-'
    try:
        out = subprocess.run(STATUS_CMD, shell=True, capture_output=True,
                             text=True, timeout=25).stdout.splitlines()
        return next((l.strip() for l in reversed(out) if l.strip()), '-')[:60]
    except Exception as e:
        return type(e).__name__


def rotate_if_big():
    try:
        if os.path.getsize(LOG) > MAX_BYTES:
            lines = open(LOG, errors='replace').read().splitlines()
            os.replace(LOG, LOG + '.1')
            with open(LOG, 'w') as f:
                f.write('\n'.join(lines[-43200:]) + '\n')
    except OSError:
        pass


def main():
    now = time.strftime('%Y-%m-%d %H:%M')
    try:
        opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
        login = urllib.parse.urlencode({'username': QB_USER, 'password': QB_PASSWORD}).encode()
        opener.open(QB_URL + '/api/v2/auth/login', data=login, timeout=12)
        transfer = json.loads(opener.open(QB_URL + '/api/v2/transfer/info', timeout=12).read())
        torrents = json.loads(opener.open(QB_URL + '/api/v2/torrents/info', timeout=40).read())
        up_n = sum(1 for t in torrents if t.get('upspeed', 0) > 0)
        dl_n = sum(1 for t in torrents if t.get('dlspeed', 0) > 0)
        row = '%s,%d,%d,%d,%d,%s,%s,%d' % (
            now, transfer['up_info_speed'] // 1024, transfer['dl_info_speed'] // 1024,
            up_n, dl_n, transfer['connection_status'], status(), len(torrents))
    except Exception as e:
        row = '%s,ERR,%s,,,,%s,' % (now, type(e).__name__, status())
    rotate_if_big()
    try:
        with open(LOG, 'a') as f:
            f.write(row + '\n')
    except OSError as e:
        print('cannot write %s: %s' % (LOG, e), file=sys.stderr)
        return 1
    print(row)
    return 0


if __name__ == '__main__':
    sys.exit(main())
