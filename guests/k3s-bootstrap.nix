{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  fluxDir = "${inputs.k8s}/clusters/homelab/flux-system";
  bootstrap = pkgs.writeShellApplication {
    name = "k3s-flux-bootstrap";
    runtimeInputs = [ pkgs.coreutils ];
    text = builtins.readFile ./k3s-bootstrap.sh;
  };
in
{
  sops.secrets.flux_sops_age_key = {
    restartUnits = [ "k3s-flux-bootstrap.service" ];
  };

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
      ExecStart = "${lib.getExe bootstrap} ${fluxDir}";
    };
  };
}
