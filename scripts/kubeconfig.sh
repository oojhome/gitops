#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

mkdir -p "$HOME/.kube"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

# VM host keys live on their disks; skip TOFU for local bridge guests.
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@kube-1 cat /etc/rancher/k3s/k3s.yaml > "$tmp"
sed "s#https://127.0.0.1:6443#https://10.0.0.11:6443#" "$tmp" > "$HOME/.kube/homelab.yaml"
chmod 600 "$HOME/.kube/homelab.yaml"
