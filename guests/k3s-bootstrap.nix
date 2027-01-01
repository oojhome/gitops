{
  config,
  inputs,
  ...
}:
let
  fluxDir = inputs.k8s + "/clusters/homelab/flux-system";
in
{
  sops.secrets.flux_sops_age_key = { };

  sops.templates."flux-sops-age" = {
    content = ''
      apiVersion: v1
      kind: Secret
      metadata:
        name: sops-age
        namespace: flux-system
      stringData:
        age.agekey: ${config.sops.placeholder.flux_sops_age_key}
    '';
    restartUnits = [ "k3s.service" ];
  };

  services.k3s.manifests = {
    "00-gotk-components" = {
      target = "00-gotk-components.yaml";
      source = fluxDir + "/gotk-components.yaml";
    };
    "02-gotk-sync" = {
      target = "02-gotk-sync.yaml";
      source = fluxDir + "/gotk-sync.yaml";
    };
  };

  systemd.tmpfiles.rules = [
    "L+ /var/lib/rancher/k3s/server/manifests/01-sops-age.yaml - - - - ${
      config.sops.templates."flux-sops-age".path
    }"
  ];
}
