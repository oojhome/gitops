#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

bootstrap="$(nix eval --raw .#nixosConfigurations --apply '
  configs:
  let
    guests = configs.homelab-wsl.config.homelab.guests;
    bootstrap = builtins.head (
      builtins.filter (name: configs.${name}.config.services.k3s.clusterInit) guests
    );
  in
  "${bootstrap} ${configs.${bootstrap}.config.homelab.vm.ip}"
')"
read -r bootstrap_host bootstrap_ip <<< "$bootstrap"

mkdir -p "$HOME/.kube"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

# VM host keys live on their disks and change if a disk is reset; skip TOFU for
# local bridge guests over the host-only bridge network.
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "root@${bootstrap_host}" cat /etc/rancher/k3s/k3s.yaml > "$tmp"
sed "s#https://127.0.0.1:6443#https://${bootstrap_ip}:6443#" "$tmp" > "$HOME/.kube/homelab.yaml"
chmod 600 "$HOME/.kube/homelab.yaml"
