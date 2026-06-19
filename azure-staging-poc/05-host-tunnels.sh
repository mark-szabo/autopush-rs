#!/usr/bin/env bash
# 05-host-tunnels.sh — start hosting the dev tunnel so the public URLs go live.
# Hosts in the foreground by default (Ctrl-C to stop); pass --bg to detach.
set -euo pipefail
export PATH="$HOME/bin:$HOME/.local/bin:$PATH"   # devtunnel installs to ~/bin
HERE="$(cd "$(dirname "$0")" && pwd)"
TUNNEL_ID="${TUNNEL_ID:-autopush-poc}"

command -v devtunnel >/dev/null 2>&1 || { echo "devtunnel not installed — run ./00-prereqs.sh"; exit 1; }
devtunnel show "$TUNNEL_ID" >/dev/null 2>&1 || { echo "tunnel '$TUNNEL_ID' missing — run ./02-tunnels.sh"; exit 1; }

if [ "${1:-}" = "--bg" ]; then
  nohup devtunnel host "$TUNNEL_ID" > "$HERE/devtunnel-host.log" 2>&1 &
  echo "hosting in background (pid $!); log: $HERE/devtunnel-host.log"
  echo "give it a few seconds, then (re-)run ./02-tunnels.sh to capture URLs and ./03-config.sh."
else
  echo "hosting '$TUNNEL_ID' in foreground (Ctrl-C to stop) ..."
  exec devtunnel host "$TUNNEL_ID"
fi
