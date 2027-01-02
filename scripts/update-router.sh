#!/usr/bin/env bash
# Push an OpenWrt sysupgrade image to the router over SSH.
# Usage: update-router.sh [image-file]
# Env: ROUTER_HOST (default root@ax3000t), ROUTER_RELEASE (optional firmware-v* tag)
set -euo pipefail

repo="${ROUTER_RELEASE_REPO:-oojhome/gitops}"
host="${ROUTER_HOST:-root@ax3000t}"
image="${1:-}"
remote="/tmp/openwrt-sysupgrade.img"

usage() {
  cat <<'EOF'
Push an OpenWrt sysupgrade image to the router over SSH.
Usage: update-router.sh [image-file]
Env: ROUTER_HOST (default root@ax3000t), ROUTER_RELEASE (optional firmware-v* tag)
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

check_sha256() {
  local dir="$1" sums="$2" file="$3" expected actual
  expected="$(awk -v name="$file" '{ f = $2; sub(/^\*/, "", f); if (f == name) { print $1; exit } }' "$dir/$sums")"
  [ -n "$expected" ] || die "no checksum for $file in $sums"
  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "$dir/$file" | awk '{ print $1 }')"
  else
    actual="$(shasum -a 256 "$dir/$file" | awk '{ print $1 }')"
  fi
  [ "$actual" = "$expected" ] || die "SHA-256 mismatch for $file"
}

case "$image" in
  -h | --help)
    usage
    exit 0
    ;;
esac

workdir=""
cleanup() {
  if [ -n "$workdir" ] && [ -d "$workdir" ]; then rm -rf -- "$workdir"; fi
}
trap cleanup EXIT

if [ -n "$image" ]; then
  [ -f "$image" ] || die "image not found: $image"
  dir="$(cd "$(dirname -- "$image")" && pwd)"
  file="$(basename -- "$image")"
  if [ -f "$dir/SHA256SUMS" ]; then check_sha256 "$dir" SHA256SUMS "$file"; fi
else
  command -v gh >/dev/null 2>&1 || die "gh is required to download releases"
  tag="${ROUTER_RELEASE:-}"
  if [ -z "$tag" ]; then
    tag="$(gh release list --repo "$repo" --limit 100 --json tagName,publishedAt,isDraft --jq '
      map(select(.isDraft == false and (.tagName | startswith("firmware-v"))))
      | sort_by(.publishedAt) | reverse | .[0].tagName // empty
    ')" || die "failed to list releases in $repo"
  fi
  [ -n "$tag" ] || die "no firmware-v* release found in $repo"
  workdir="$(mktemp -d)"
  echo "Downloading $tag from $repo"
  gh release download "$tag" --repo "$repo" --dir "$workdir" --pattern '*sysupgrade*' --pattern SHA256SUMS     || die "failed to download firmware release $tag"
  image="$(find "$workdir" -maxdepth 1 -type f -name '*sysupgrade*' | head -n 1)"
  [ -n "$image" ] || die "no sysupgrade image in release $tag"
  [ -f "$workdir/SHA256SUMS" ] || die "release $tag is missing SHA256SUMS"
  check_sha256 "$workdir" SHA256SUMS "$(basename -- "$image")"
fi

echo "Flashing $(basename -- "$image") to $host"
scp -O "$image" "$host:$remote"
ssh "$host" 'sysupgrade -T /tmp/openwrt-sysupgrade.img'
ssh "$host" 'sysupgrade /tmp/openwrt-sysupgrade.img' || true
