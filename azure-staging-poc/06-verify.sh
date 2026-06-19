#!/usr/bin/env bash
# 06-verify.sh — smoke test the running stack.
#   1. heartbeat on both services
#   2. full push round-trip (WS register -> HTTP POST -> WS delivery) via the
#      local ports, and again over the public tunnel if .tunnels.env exists.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PY="$HERE/.venv/bin/python"
[ -x "$PY" ] || { echo "client venv missing — run ./00-prereqs.sh"; exit 1; }

echo "== heartbeats =="
for s in "autoconnect http://localhost:8080" "autoendpoint http://localhost:8082"; do
  set -- $s
  code=$(curl -fsS -o /dev/null -w '%{http_code}' "$2/__heartbeat__" || echo "ERR")
  echo "  $1 /__heartbeat__ -> $code"
  [ "$code" = "200" ] || { echo "  FAIL"; exit 1; }
done

echo "== local round-trip =="
"$PY" "$HERE/roundtrip_test.py" --ws ws://localhost:8080

if [ -f "$HERE/.tunnels.env" ]; then
  # shellcheck disable=SC1091
  . "$HERE/.tunnels.env"
  echo "== public round-trip via dev tunnel =="
  "$PY" "$HERE/roundtrip_test.py" \
    --ws "wss://$AUTOCONNECT_TUNNEL_HOST/" \
    --expect-endpoint-host "$AUTOEND_TUNNEL_HOST"
fi
echo "VERIFY OK ✅"
