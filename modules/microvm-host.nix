{
  lib,
  pkgs,
  self,
  ...
}:
let
  nodes = import ../guests/kube-nodes.nix;
in
{
  sops.secrets.k3s_cluster_token = { };

  microvm.vms = lib.genAttrs (lib.attrNames nodes) (_: {
    flake = self;
  });

  networking = {
    nat = {
      enable = true;
      internalInterfaces = [ "virbr0" ];
    };

    extraHosts = lib.concatStringsSep "\n" (
      lib.mapAttrsToList (name: node: "${node.ip} ${name}") nodes
    );
  };

  systemd = {
    services =
      lib.listToAttrs (
        lib.concatMap (name: [
          {
            name = "microvm@${name}";
            value = {
              after = [ "stage-k3s-token.service" ];
            }
            // lib.optionalAttrs (name == "kube-2") {
              serviceConfig.ExecStartPre = [
                (lib.escapeShellArgs [
                  "${pkgs.curl}/bin/curl"
                  "-ksf"
                  "--retry"
                  "120"
                  "--retry-delay"
                  "2"
                  "--retry-connrefused"
                  "--max-time"
                  "5"
                  "https://10.0.0.11:6443/cacerts"
                ])
              ];
            }
            // lib.optionalAttrs (name == "kube-3") {
              serviceConfig.ExecStartPre = [
                (lib.escapeShellArgs [
                  "${pkgs.curl}/bin/curl"
                  "-ksf"
                  "--retry"
                  "120"
                  "--retry-delay"
                  "2"
                  "--retry-connrefused"
                  "--max-time"
                  "5"
                  "https://10.0.0.12:6443/cacerts"
                ])
              ];
            };
          }
          {
            name = "microvm-virtiofsd@${name}";
            value.after = [ "stage-k3s-token.service" ];
          }
        ]) (lib.attrNames nodes)
      )
      // {
        firewall.enable = lib.mkForce true;

        stage-k3s-token = {
          description = "Stage k3s cluster token for guest virtiofs";
          wantedBy = [ "multi-user.target" ];
          after = [ "sops-install-secrets.service" ];
          before = lib.concatMap (name: [
            "microvm@${name}.service"
            "microvm-virtiofsd@${name}.service"
          ]) (lib.attrNames nodes);
          serviceConfig.Type = "oneshot";
          script = ''
            rm -f /run/k3s-token/token
            install -D -m 0400 /run/secrets/k3s_cluster_token /run/k3s-token/token
          '';
        };
      };

    network = {
      enable = true;

      netdevs.virbr0.netdevConfig = {
        Name = "virbr0";
        Kind = "bridge";
      };

      networks = {
        "20-microvm-bridge" = {
          matchConfig.Name = "virbr0";
          addresses = [ { Address = "10.0.0.1/24"; } ];
          networkConfig.ConfigureWithoutCarrier = true;
        };

        "30-microvm-taps" = {
          matchConfig.Name = "vm-*";
          networkConfig.Bridge = "virbr0";
        };
      };
    };
  };
}
