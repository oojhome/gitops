#!/usr/bin/env bash
set -euo pipefail

if [ "${EVENT_NAME:-}" = "pull_request" ]; then
  range="$PR_BASE..$PR_HEAD"
elif [ -z "${PUSH_BEFORE:-}" ] || [ "$PUSH_BEFORE" = "0000000000000000000000000000000000000000" ]; then
  range="HEAD~1..HEAD"
else
  range="$PUSH_BEFORE..$PUSH_AFTER"
fi

nix develop . --command cog check --ignore-merge-commits --ignore-fixup-commits "$range"
