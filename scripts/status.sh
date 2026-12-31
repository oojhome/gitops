#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/homelab.yaml}"

kubectl get nodes -o wide
kubectl -n flux-system get pods
kubectl -n hello get pods -o wide
flux get kustomizations
