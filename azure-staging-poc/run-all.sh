#!/usr/bin/env bash
# run-all.sh — one-shot bring-up of the autopush-rs staging POC on a fresh VM.
#
# Runs every step in the right order so the END RESULT is a public, working
# Web Push endpoint (heartbeats OK + a real push round-trip over the public URL).
#
# BUILDS THE DOCKER IMAGES EXACTLY ONCE. The stack is brought up only after the
# public tunnel hostname is known, so there is no "localhost-then-rebuild" pass:
# 04-up.sh is the only step that builds, and it runs a single time.
#
# Two unavoidable manual touchpoints:
#   1. devtunnel login is INTERACTIVE — this script pauses on step 01 for the
#      browser/device-code flow. Complete it and the script continues.
#   2. On a brand-new VM where 00-prereqs.sh just INSTALLED Docker, your shell
#      won't have docker-group access until you log out/in. If that's the case
#      this script tells you and exits; log back in and re-run it.
#
# Re-runnable: the tunnel is reused, keys are preserved, the build is cached.
#
# Override the tunnel name with TUNNEL_ID=... ./run-all.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
export PATH="$HOME/bin:$HOME/.local/bin:$PATH"   # devtunnel installs to ~/bin

step() { echo; echo "════════════════════ $* ════════════════════"; }

step "00 — prerequisites (docker, devtunnel, python venv)"
./00-prereqs.sh

# Fail fast & friendly if Docker was just installed and the group isn't live yet.
if ! docker info >/dev/null 2>&1; then
  cat <<'EOF'

Docker is installed but this shell can't reach the daemon yet — this happens
right after a fresh Docker install (your user isn't in the 'docker' group in
THIS shell session). Fix it, then re-run this script:

    newgrp docker        # or simply log out and back in
    ./run-all.sh

EOF
  exit 1
fi

step "01 — devtunnel login (INTERACTIVE: complete the prompt to continue)"
./01-login.sh

step "02 — create the anonymous tunnel + forward ports 8080/8082"
./02-tunnels.sh --create-only

step "05 — start hosting the tunnel in the background (assigns public URLs)"
./05-host-tunnels.sh --bg

step "02 — capture the assigned public hostnames"
echo "waiting for the dev-tunnel URLs to be published ..."
for _ in $(seq 1 30); do
  grep -qE 'https://[a-z0-9-]+-8082\.[a-z0-9.]*devtunnels\.ms' devtunnel-host.log 2>/dev/null && break
  sleep 1
done
./02-tunnels.sh

step "03 — generate CRYPTO_KEY/AUTH_KEY + write .env with the public endpoint"
./03-config.sh

step "04 — build images (ONCE) and bring up the stack"
./04-up.sh

step "06 — verify: heartbeats + push round-trip (local and public)"
./06-verify.sh

# shellcheck disable=SC1091
. "$HERE/.tunnels.env"
cat <<EOF

════════════════════ POC IS UP ════════════════════
Push server (WSS) — browser push-server setting:
    wss://${AUTOCONNECT_TUNNEL_HOST}/
App-server endpoint base (HTTPS):
    https://${AUTOEND_TUNNEL_HOST}

Keep the background 'devtunnel host' process alive (see devtunnel-host.log) to
keep these URLs live. Tear everything down with ./99-teardown.sh --tunnel
EOF
