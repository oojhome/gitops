#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [ ! -f "$HOME/.ssh/id_ed25519" ]; then
  echo "Missing ~/.ssh/id_ed25519 (admin SSH key); restore it before bootstrapping." >&2
  exit 1
fi

just switch
echo "Waiting for nodes and Flux..."

expected_nodes="$(nix eval --raw .#nixosConfigurations.homelab-wsl.config.homelab.guests --apply 'g: builtins.toString (builtins.length g)')"
kubeconfig="$HOME/.kube/homelab.yaml"
nodes_ready=false
for _ in $(seq 1 120); do
  if just kubeconfig >/dev/null 2>&1 &&
    KUBECONFIG="$kubeconfig" kubectl get nodes --no-headers 2>/dev/null |
      awk -v want="$expected_nodes" '$2 == "Ready" { n++ } END { exit (n == want ? 0 : 1) }'; then
    nodes_ready=true
    break
  fi
  sleep 5
done
if [ "$nodes_ready" != true ]; then
  KUBECONFIG="$kubeconfig" kubectl get nodes -o wide >&2 || true
  echo "Timed out waiting for ${expected_nodes} Ready nodes." >&2
  exit 1
fi

flux_ready=false
for _ in $(seq 1 60); do
  if KUBECONFIG="$kubeconfig" kubectl -n flux-system wait kustomization/flux-system \
    --for=condition=Ready --timeout=5s >/dev/null 2>&1; then
    flux_ready=true
    break
  fi
  sleep 5
done
if [ "$flux_ready" != true ]; then
  echo "Timed out waiting for Flux to become Ready." >&2
  exit 1
fi

just status
