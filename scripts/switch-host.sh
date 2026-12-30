#!/usr/bin/env bash
set -euo pipefail

prompt=true
if [ "${1:-}" = "--no-prompt" ]; then
  prompt=false
  shift
fi

host=${1:?usage: switch-host.sh [--no-prompt] <host>}

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo_root"

if [ "$prompt" = true ]; then
  echo "WARNING: manual deployment bypasses the reviewed GitOps workflow." >&2
  echo "Prefer merging to main. Use this only for bootstrap or recovery." >&2
  if ! read -r -p "Type 'yes' to switch '$host' manually: " answer || [ "$answer" != "yes" ]; then
    echo "Aborted." >&2
    exit 1
  fi
fi

if [ "$host" = "homelab" ] && [ ! -f "hosts/homelab/hardware-configuration.nix" ] && [ -f /etc/nixos/hardware-configuration.nix ]; then
  cp /etc/nixos/hardware-configuration.nix "hosts/homelab/hardware-configuration.nix"
  git add "hosts/homelab/hardware-configuration.nix"
fi

exec nh os switch ".#$host"
