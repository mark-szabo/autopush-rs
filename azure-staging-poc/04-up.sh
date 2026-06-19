#!/usr/bin/env bash
# 04-up.sh — build (if needed) and start the stack, then wait for health.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
[ -f .env ] || { echo ".env missing — run ./03-config.sh"; exit 1; }

echo "building + starting redis + autoconnect + autoendpoint ..."
docker compose up -d --build

# Wait for both heartbeat endpoints (Mozilla dockerflow convention).
wait_health() {
  local name="$1" url="$2" i
  for i in $(seq 1 60); do
    if curl -fsS -o /dev/null "$url" 2>/dev/null; then echo "  $name healthy ($url)"; return 0; fi
    sleep 2
  done
  echo "  ERROR: $name never became healthy ($url)"; return 1
}
echo "waiting for health ..."
wait_health autoconnect  "http://localhost:8080/__heartbeat__"
wait_health autoendpoint "http://localhost:8082/__heartbeat__"

docker compose ps
echo "stack is up."
