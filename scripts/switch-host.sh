#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo_root"

echo "WARNING: manual deployment bypasses the reviewed GitOps workflow." >&2
echo "Prefer merging to main. Use this only for bootstrap or recovery." >&2
if ! read -r -p "Type 'yes' to switch 'homelab-wsl' manually: " answer || [ "$answer" != "yes" ]; then
  echo "Aborted." >&2
  exit 1
fi

exec nh os switch .#homelab-wsl
