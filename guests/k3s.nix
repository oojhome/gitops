{
  config,
  inventory,
  lib,
  ...
}:
let
  name = config.networking.hostName;
  node = inventory.nodes.${name};
  bootstrapName = lib.findFirst (
    n: inventory.nodes.${n}.bootstrap
  ) (throw "no bootstrap node in inventory") (builtins.attrNames inventory.nodes);
in
{
  microvm.shares = [
    {
      source = "/run/k3s-token";
      mountPoint = "/run/k3s-token";
      tag = "k3s-token";
      proto = "virtiofs";
      readOnly = true;
    }
  ];

  networking.firewall = {
    allowedTCPPorts = [
      2379
      2380
      6443
      10250
      10256
    ];
    allowedUDPPorts = [ 8472 ];
  };

  services.k3s = {
    enable = true;
    role = "server";
    clusterInit = node.bootstrap;
    serverAddr = lib.mkIf (!node.bootstrap) "https://${inventory.nodes.${bootstrapName}.ip}:6443";
    tokenFile = "/run/k3s-token/token";
    nodeIP = node.ip;
  };
}
