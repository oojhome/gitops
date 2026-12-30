{ lib, self, ... }:
let
  nodes = import ../guests/kube-nodes.nix;
in
{
  sops.secrets.k3s_cluster_token.path = "/run/k3s-token/token";

  microvm = {
    autostart = lib.attrNames nodes;
    vms = lib.genAttrs (lib.attrNames nodes) (_: {
      flake = self;
    });
  };

  systemd.services = lib.listToAttrs (
    lib.concatMap (name: [
      {
        name = "microvm@${name}";
        value.after = [ "sops-install-secrets.service" ];
      }
      {
        name = "microvm-virtiofsd@${name}";
        value.after = [ "sops-install-secrets.service" ];
      }
    ]) (lib.attrNames nodes)
  );

  networking = {
    useNetworkd = true;

    nat = {
      enable = true;
      internalInterfaces = [ "virbr0" ];
    };

    extraHosts = lib.concatStringsSep "\n" (
      lib.mapAttrsToList (name: node: "${node.ip} ${name}") nodes
    );
  };

  systemd.network = {
    enable = true;

    netdevs.virbr0.netdevConfig = {
      Name = "virbr0";
      Kind = "bridge";
    };

    networks = {
      "10-wan" = {
        matchConfig.Name = [
          "en*"
          "eth*"
        ];
        networkConfig = {
          DHCP = "ipv4";
          IPv6AcceptRA = true;
        };
      };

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
}
