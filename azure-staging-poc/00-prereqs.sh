#!/usr/bin/env bash
# 00-prereqs.sh — install everything the POC needs. Idempotent; safe to re-run.
#   - Docker engine + compose plugin
#   - git, python3 venv (for keygen + the round-trip check)
#   - devtunnel CLI (Azure dev tunnels, for public ingress)
# az CLI is optional and only used if you manage tunnels via Azure RBAC.
set -euo pipefail

need() { command -v "$1" >/dev/null 2>&1; }

echo "== Docker =="
if need docker; then
  echo "  docker present: $(docker --version)"
else
  echo "  installing docker via get.docker.com ..."
  curl -fsSL https://get.docker.com | sh
  sudo usermod -aG docker "$USER" || true
  echo "  NOTE: log out/in (or 'newgrp docker') for group change to take effect."
fi
docker compose version >/dev/null 2>&1 || { echo "  ERROR: docker compose plugin missing"; exit 1; }
echo "  compose: $(docker compose version | head -1)"

echo "== git / python =="
need git    || sudo apt-get update -y && sudo apt-get install -y git
need python3 || sudo apt-get install -y python3
python3 -m venv --help >/dev/null 2>&1 || sudo apt-get install -y python3-venv
echo "  git: $(git --version)  python: $(python3 --version)"

echo "== devtunnel CLI =="
if need devtunnel; then
  echo "  devtunnel present: $(devtunnel --version 2>&1 | head -1)"
else
  echo "  installing devtunnel ..."
  curl -sL https://aka.ms/DevTunnelCliInstall | bash
  # installer drops the binary in ~/bin or ~/.local/bin; make sure it's on PATH
  export PATH="$HOME/bin:$HOME/.local/bin:$PATH"
  need devtunnel && echo "  installed: $(devtunnel --version 2>&1 | head -1)" \
                 || echo "  NOTE: add the devtunnel install dir to PATH, then re-run."
fi

echo "== client venv (websockets + httpx for 06-verify.sh) =="
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ ! -d "$HERE/.venv" ]; then
  python3 -m venv "$HERE/.venv"
  "$HERE/.venv/bin/pip" -q install --upgrade pip
fi
"$HERE/.venv/bin/pip" -q install websockets httpx
echo "  venv ready at $HERE/.venv"

echo "Prereqs OK."
