{
  config,
  lib,
  k8s,
  ...
}:
let
  fluxDir = "${k8s}/clusters/homelab/flux-system";
in
{
  systemd.services.k3s-flux-bootstrap = {
    description = "Apply pinned Flux bootstrap manifests";
    after = [ "k3s.service" ];
    wants = [ "k3s.service" ];
    wantedBy = [ "multi-user.target" ];
    environment.KUBECONFIG = "/etc/rancher/k3s/k3s.yaml";
    path = [ config.services.k3s.package ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      TimeoutStartSec = "720s";
    };
    script = ''
      set -euo pipefail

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

      apply_flux() {
        k3s kubectl apply --server-side --field-manager=homelab-bootstrap --request-timeout=30s -f ${lib.escapeShellArg "${fluxDir}/gotk-components.yaml"} &&
          k3s kubectl wait --for=condition=Established --timeout=60s crd/gitrepositories.source.toolkit.fluxcd.io crd/kustomizations.kustomize.toolkit.fluxcd.io &&
          k3s kubectl apply --server-side --field-manager=homelab-bootstrap --request-timeout=30s -f ${lib.escapeShellArg "${fluxDir}/gotk-sync.yaml"}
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
    '';
  };
}
