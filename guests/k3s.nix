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
    n: (inventory.nodes.${n}.bootstrap or false)
  ) (throw "no bootstrap node in inventory") (builtins.attrNames inventory.nodes);
in
{
  sops.secrets.k3s_cluster_token = {
    restartUnits = [ "k3s.service" ];
  };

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
    tokenFile = config.sops.secrets.k3s_cluster_token.path;
    nodeIP = node.ip;
  };
}
