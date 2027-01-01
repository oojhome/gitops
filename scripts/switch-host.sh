#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo_root"

current_host="$(hostnamectl --static 2>/dev/null || hostname)"
if [ "$current_host" != "homelab-wsl" ]; then
  echo "Refusing to switch: current host is '$current_host', expected 'homelab-wsl'." >&2
  exit 1
fi

echo "WARNING: manual deployment bypasses the reviewed GitOps workflow." >&2
echo "Prefer merging to main. Use this only for bootstrap or recovery." >&2
if ! read -r -p "Type 'yes' to switch 'homelab-wsl' manually: " answer || [ "$answer" != "yes" ]; then
  echo "Aborted." >&2
  exit 1
fi

exec nh os switch .#homelab-wsl
