flux_dir=$1

wait_for_api() {
  for _ in $(seq 1 60); do
    if k3s kubectl get --raw=/readyz --request-timeout=10s >/dev/null 2>&1; then
      return 0
    fi
    sleep 5
  done
  echo "k3s API did not become ready" >&2
  return 1
}

apply_sops_age_secret() {
  k3s kubectl -n flux-system create secret generic sops-age \
    --from-file=age.agekey=/run/secrets/flux_sops_age_key \
    --dry-run=client -o yaml | k3s kubectl apply -f -
}

apply_flux() {
  k3s kubectl apply --server-side --field-manager=homelab-bootstrap --request-timeout=30s -f "${flux_dir}/gotk-components.yaml" &&
    k3s kubectl wait --for=condition=Established --timeout=60s crd/gitrepositories.source.toolkit.fluxcd.io crd/kustomizations.kustomize.toolkit.fluxcd.io &&
    apply_sops_age_secret &&
    k3s kubectl apply --server-side --field-manager=homelab-bootstrap --request-timeout=30s -f "${flux_dir}/gotk-sync.yaml"
}

wait_for_api

for attempt in $(seq 1 3); do
  if apply_flux; then
    exit 0
  fi
  echo "Flux bootstrap attempt $attempt failed; retrying" >&2
  sleep 10
done

echo "Flux bootstrap failed after 3 attempts" >&2
exit 1
