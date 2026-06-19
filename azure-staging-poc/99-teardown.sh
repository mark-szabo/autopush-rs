#!/usr/bin/env bash
# 99-teardown.sh — tear everything down. Stack always; tunnel with --tunnel.
set -euo pipefail
export PATH="$HOME/bin:$HOME/.local/bin:$PATH"   # devtunnel installs to ~/bin
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
TUNNEL_ID="${TUNNEL_ID:-autopush-poc}"

echo "stopping stack + removing volumes ..."
docker compose down -v || true

if [ "${1:-}" = "--tunnel" ]; then
  pkill -f "devtunnel host $TUNNEL_ID" 2>/dev/null || true
  if command -v devtunnel >/dev/null 2>&1 && devtunnel show "$TUNNEL_ID" >/dev/null 2>&1; then
    devtunnel delete "$TUNNEL_ID" -f && echo "deleted tunnel $TUNNEL_ID"
  fi
  rm -f "$HERE/.tunnels.env"
fi
echo "teardown done."
