{ lib, self, ... }:
let
  nodes = import ../guests/kube-nodes.nix;
in
{
  microvm = {
    autostart = lib.attrNames nodes;
    vms = lib.genAttrs (lib.attrNames nodes) (_: {
      flake = self;
    });
  };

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
