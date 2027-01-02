#!/usr/bin/env bash
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/homelab.yaml}"
timeout_seconds="${ROLLOUT_TIMEOUT:-300}"
nodes=(kube-2 kube-3 kube-1)

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl is required to roll microvms." >&2
  exit 1
fi

if ! kubectl get nodes >/dev/null 2>&1; then
  echo "Cannot connect to the cluster with KUBECONFIG=${KUBECONFIG}." >&2
  exit 1
fi

for node in "${nodes[@]}"; do
  if ! kubectl get node "$node" >/dev/null 2>&1; then
    echo "Node ${node} does not exist in the cluster." >&2
    exit 1
  fi

  echo "Draining ${node}..."
  kubectl cordon "$node"
  kubectl drain "$node" --ignore-daemonsets --delete-emptydir-data --timeout=120s

  echo "Restarting microvm@${node}..."
  sudo systemctl restart "microvm@${node}"

  echo "Waiting for ${node} and the cluster to become Ready..."
  ready=false
  deadline=$((SECONDS + timeout_seconds))
  while (( SECONDS < deadline )); do
    status="$(kubectl get node "$node" -o jsonpath='{range .status.conditions[?(@.type=="Ready")]}{.status}{end}' 2>/dev/null || true)"
    if [[ "$status" == "True" ]] && kubectl get --raw='/readyz' >/dev/null 2>&1; then
      ready=true
      break
    fi
    sleep 5
  done

  if [[ "$ready" != true ]]; then
    echo "Timed out waiting for ${node} and the cluster to become Ready; ${node} remains cordoned." >&2
    exit 1
  fi

  kubectl uncordon "$node"
  echo "${node} is Ready."
done
