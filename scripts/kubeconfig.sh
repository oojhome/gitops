#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

kube1_ip="$(nix eval --raw .#nixosConfigurations.kube-1.config.homelab.vm.ip)"

mkdir -p "$HOME/.kube"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

# VM host keys live on their disks and change if a disk is reset; skip TOFU for
# local bridge guests over the host-only bridge network.
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@kube-1 cat /etc/rancher/k3s/k3s.yaml > "$tmp"
sed "s#https://127.0.0.1:6443#https://${kube1_ip}:6443#" "$tmp" > "$HOME/.kube/homelab.yaml"
chmod 600 "$HOME/.kube/homelab.yaml"
