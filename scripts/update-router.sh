#!/usr/bin/env bash
# Update an OpenWrt router (Xiaomi AX3000T) over SSH using sysupgrade.
#
# Usage:
#   scripts/update-router.sh [host] [image-or-tag] [--reset]
#   scripts/update-router.sh --host HOST --image IMAGE_OR_TAG [--reset]
#   scripts/update-router.sh --help
#
# Arguments:
#   host            SSH target (default: $ROUTER_HOST or root@ax3000t).
#   image-or-tag    Local sysupgrade image path, or a firmware-v* Git tag.
#                   Default: newest firmware-v* GitHub Release in oojhome/gitops.
#   --reset         Run sysupgrade -n on the router (discard saved config and
#                   use the defaults baked into the image).
#
# Environment:
#   ROUTER_HOST           Default SSH target (root@ax3000t).
#   ROUTER_RELEASE_REPO   GitHub repository for releases (oojhome/gitops).
#
# Semantics:
#   Without --reset, sysupgrade keeps saved OpenWrt config on the router.
#   With --reset, sysupgrade -n discards saved config; the image itself still
#   ships /etc/uci-defaults/99-homelab (hostname ax3000t) and
#   /etc/dropbear/authorized_keys with the admin public key. No root password
#   is set and no WiFi credentials or private keys are stored in the repo.
#
# Requires: ssh, scp, gh (for release images), and sha256sum or shasum.

set -euo pipefail

repo="${ROUTER_RELEASE_REPO:-oojhome/gitops}"
host="${ROUTER_HOST:-root@ax3000t}"
host_set=false
image_set=false
reset=false
image_arg=""
remote_image="/tmp/openwrt-sysupgrade.img"

usage() {
  sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() {
  echo "error: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum < "$1" | awk '{ print $1 }'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 < "$1" | awk '{ print $1 }'
  else
    die "need sha256sum or shasum to verify checksums"
  fi
}

verify_sha256() {
  local file="$1"
  local sums="$2"
  local name="$3"
  local expected actual

  expected="$(awk -v target="$name" '{
    file = $2
    sub(/^\*/, "", file)
    if (file == target) {
      print $1
      exit
    }
  }' "$sums")"
  if [ -z "$expected" ]; then
    die "no checksum entry for $name in $sums"
  fi

  actual="$(sha256_file "$file")"
  if [ "$actual" != "$expected" ]; then
    die "SHA-256 mismatch for $name (expected $expected, got $actual)"
  fi
  echo "Verified SHA-256 for $name"
}

resolve_latest_tag() {
  local tag
  need_cmd gh
  tag="$(gh release list --repo "$repo" --limit 100 --json tagName,publishedAt,isDraft --jq '
    map(select(.isDraft == false and (.tagName | startswith("firmware-v"))))
    | sort_by(.publishedAt)
    | reverse
    | .[0].tagName // empty
  ')" || die "failed to list releases in $repo"
  if [ -z "$tag" ]; then
    die "no firmware-v* release found in $repo"
  fi
  printf '%s\n' "$tag"
}

positional=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --reset)
      reset=true
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --host)
      [ "$#" -ge 2 ] || die "--host requires a value"
      host="$2"
      host_set=true
      shift
      ;;
    --host=*)
      host="${1#--host=}"
      host_set=true
      ;;
    --image)
      [ "$#" -ge 2 ] || die "--image requires a value"
      image_arg="$2"
      image_set=true
      shift
      ;;
    --image=*)
      image_arg="${1#--image=}"
      image_set=true
      ;;
    --)
      shift
      while [ "$#" -gt 0 ]; do
        positional+=("$1")
        shift
      done
      break
      ;;
    -*)
      die "unknown option: $1 (see --help)"
      ;;
    *)
      positional+=("$1")
      ;;
  esac
  shift
done

# Positionals map to host then image-or-tag; flags can set either explicitly.
idx=0
if [ "$host_set" = false ] && [ "${#positional[@]}" -gt 0 ]; then
  host="${positional[0]}"
  idx=1
fi
if [ "$image_set" = false ] && [ "${#positional[@]}" -gt "$idx" ]; then
  image_arg="${positional[$idx]}"
  idx=$((idx + 1))
fi
if [ "${#positional[@]}" -gt "$idx" ]; then
  die "too many arguments (see --help)"
fi

[ -n "$host" ] || die "host cannot be empty"
case "$host" in
  -*) die "host must not start with '-'" ;;
esac

need_cmd ssh
need_cmd scp

tag=""
image_file=""
if [ -n "$image_arg" ]; then
  if [ -f "$image_arg" ]; then
    image_file="$image_arg"
  elif [[ "$image_arg" == firmware-v* ]]; then
    tag="$image_arg"
  else
    die "'$image_arg' is not a local file or firmware-v* release tag"
  fi
fi

workdir=""
cleanup() {
  if [ -n "$workdir" ] && [ -d "$workdir" ]; then
    rm -rf -- "$workdir"
  fi
}
trap cleanup EXIT

if [ -n "$tag" ] || [ -z "$image_file" ]; then
  need_cmd gh
  if [ -z "$tag" ]; then
    tag="$(resolve_latest_tag)"
  fi
  echo "Using release $tag from $repo"

  assets="$(gh release view "$tag" --repo "$repo" --json assets --jq '.assets[].name')" \
    || die "release $tag not found in $repo"

  image_name=""
  has_sums=false
  while IFS= read -r asset; do
    case "$asset" in
      SHA256SUMS) has_sums=true ;;
    esac
    if [ -z "$image_name" ]; then
      case "$asset" in
        *sysupgrade*) image_name="$asset" ;;
      esac
    fi
  done <<< "$assets"
  [ -n "$image_name" ] || die "no sysupgrade image asset found in release $tag"

  workdir="$(mktemp -d)"
  echo "Downloading $image_name from release $tag"
  gh release download "$tag" --repo "$repo" --dir "$workdir" --pattern "$image_name" \
    || die "failed to download $image_name from release $tag"

  if [ "$has_sums" = true ]; then
    gh release download "$tag" --repo "$repo" --dir "$workdir" --pattern SHA256SUMS \
      || die "failed to download SHA256SUMS from release $tag"
    verify_sha256 "$workdir/$image_name" "$workdir/SHA256SUMS" "$image_name"
  else
    echo "warning: release $tag has no SHA256SUMS asset; skipping checksum verification" >&2
  fi
  image_file="$workdir/$image_name"
else
  sums="$(dirname -- "$image_file")/SHA256SUMS"
  if [ -f "$sums" ]; then
    verify_sha256 "$image_file" "$sums" "$(basename -- "$image_file")"
  fi
fi

[ -f "$image_file" ] || die "image not found: $image_file"
[ -s "$image_file" ] || die "image is empty: $image_file"

echo "Copying $(basename -- "$image_file") to $host:$remote_image"
# -O uses the legacy scp protocol; stock OpenWrt dropbear has no sftp-server.
scp -O "$image_file" "$host:$remote_image"

if [ "$reset" = true ]; then
  echo "Running sysupgrade -n on $host (discarding saved config)"
  ssh "$host" 'sysupgrade -n /tmp/openwrt-sysupgrade.img'
else
  echo "Running sysupgrade on $host (keeping saved config)"
  ssh "$host" 'sysupgrade /tmp/openwrt-sysupgrade.img'
fi
