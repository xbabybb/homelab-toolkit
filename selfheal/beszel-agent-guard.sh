#!/usr/bin/env bash
# Restart a Beszel agent that is "running" but no longer connected to its hub.
#
# Why: on boot the agent can start before the network is up. The first dial
# fails and the process keeps running without ever retrying, so the hub shows
# the machine as offline (observed: 80 minutes of false "down"). The process
# being alive is not proof of health; an ESTABLISHED connection to the hub is.
#
# Usage:
#   beszel-agent-guard.sh            # check and restart if needed
#   beszel-agent-guard.sh --status   # print what it would do, change nothing
#
# Configuration (environment or /etc/default/beszel-agent-guard):
#   HUB_HOST:PORT   hub address. Default: parsed from HUB_URL in /etc/beszel-agent.conf
#   SERVICE         systemd unit. Default: beszel-agent
#   CONF            agent config file. Default: /etc/beszel-agent.conf
#
# Cron example (every 5 minutes, root):
#   */5 * * * * /usr/local/bin/beszel-agent-guard.sh
set -u
[ -r /etc/default/beszel-agent-guard ] && . /etc/default/beszel-agent-guard
SERVICE="${SERVICE:-beszel-agent}"
CONF="${CONF:-/etc/beszel-agent.conf}"
HUB="${HUB_HOST:-}"

# Fall back to HUB_URL from the agent config: ws://host:8090/ or "http://host:8090"
if [ -z "$HUB" ] && [ -r "$CONF" ]; then
  HUB=$(sed -nE 's/^[[:space:]]*HUB_URL=[[:space:]]*"?[a-z]+:\/\/([^/"]+).*/\1/p' "$CONF" | head -1)
fi
if [ -z "$HUB" ]; then
  logger -t beszel-agent-guard "no hub address (set HUB_HOST or HUB_URL in $CONF)"; exit 0
fi

if ! pgrep -x "$SERVICE" >/dev/null 2>&1; then
  echo "status=process-not-running (leave it to systemd)"; exit 0
fi
if ss -Htn state established 2>/dev/null | awk -v h="$HUB" '$4==h{f=1} END{exit !f}'; then
  echo "status=connected hub=$HUB"; exit 0
fi
echo "status=disconnected hub=$HUB action=restart-$SERVICE"
[ "${1:-}" = "--status" ] && exit 0
logger -t beszel-agent-guard "$SERVICE is running but has no connection to $HUB, restarting"
systemctl restart "$SERVICE"
