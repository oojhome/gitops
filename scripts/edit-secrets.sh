#!/usr/bin/env bash
set -euo pipefail

file=${1:-secrets/homelab.yaml}
cd "$(dirname "${BASH_SOURCE[0]}")/.."

status=0
sops "$file" || status=$?
if [ "$status" -ne 0 ] && [ "$status" -ne 200 ]; then
  exit "$status"
fi
