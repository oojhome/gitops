#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

bootstrap_node="$(nix eval --impure --raw --expr '
  let
    inventory = import ./guests/inventory.nix;
    name = builtins.head (builtins.filter (n: inventory.nodes.${n}.bootstrap or false) (builtins.attrNames inventory.nodes));
  in
  "${name} ${inventory.nodes.${name}.ip}"
')"
read -r host ip <<< "$bootstrap_node"

mkdir -p "$HOME/.kube"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

# VM host keys live on their disks; skip TOFU for local bridge guests.
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "root@${host}" cat /etc/rancher/k3s/k3s.yaml > "$tmp"
sed "s#https://127.0.0.1:6443#https://${ip}:6443#" "$tmp" > "$HOME/.kube/homelab.yaml"
chmod 600 "$HOME/.kube/homelab.yaml"
