#!/usr/bin/env bash
# 01-login.sh — interactive Azure dev tunnels login. RUN THIS YOURSELF.
#
# Dev tunnels require a one-time interactive login (GitHub or Microsoft/Entra
# account). It opens a browser/device-code flow, so it cannot be automated from
# an agent. From a Claude Code prompt you can run it inline with:
#
#     ! devtunnel user login
#
# or just run this script in your terminal.
set -euo pipefail
# devtunnel installs to ~/bin (or ~/.local/bin); ensure it's reachable even if
# the current shell hasn't picked up the PATH change yet.
export PATH="$HOME/bin:$HOME/.local/bin:$PATH"

command -v devtunnel >/dev/null 2>&1 || { echo "devtunnel not installed — run ./00-prereqs.sh"; exit 1; }

if devtunnel user show >/dev/null 2>&1; then
  echo "Already logged in:"
  devtunnel user show
else
  echo "Launching interactive login (GitHub: -g, Microsoft/Entra: -d) ..."
  devtunnel user login
fi
