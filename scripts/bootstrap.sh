#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [ ! -f "$HOME/.ssh/id_ed25519" ]; then
  echo "Missing ~/.ssh/id_ed25519 (admin SSH key); restore it before bootstrapping." >&2
  exit 1
fi

just switch homelab-wsl
echo "Waiting for nodes, Flux bootstrap, and hello..."

node_count="$(nix eval --impure --raw --expr 'let nodes = (import ./guests/inventory.nix).nodes; in builtins.toString (builtins.length (builtins.filter (n: nodes.${n} ? bootstrap) (builtins.attrNames nodes)))')"
nodes_ready=false
for _ in $(seq 1 120); do
  if just kubeconfig >/dev/null 2>&1 &&
    KUBECONFIG="$HOME/.kube/homelab.yaml" kubectl get nodes --no-headers 2>/dev/null |
      awk -v want="$node_count" '$2 == "Ready" { n++ } END { exit (n == want ? 0 : 1) }'; then
    nodes_ready=true
    break
  fi
  sleep 5
done
if [ "$nodes_ready" != true ]; then
  KUBECONFIG="$HOME/.kube/homelab.yaml" kubectl get nodes -o wide >&2 || true
  echo "Timed out waiting for ${node_count} Ready nodes." >&2
  exit 1
fi

flux_ready=false
for _ in $(seq 1 60); do
  if KUBECONFIG="$HOME/.kube/homelab.yaml" kubectl -n flux-system wait kustomization/flux-system \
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

if ! KUBECONFIG="$HOME/.kube/homelab.yaml" kubectl -n hello rollout status deployment/hello --timeout=300s; then
  echo "Timed out waiting for hello rollout." >&2
  exit 1
fi

just status
