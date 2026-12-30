{ config, lib, ... }:
let
  nodes = import ./kube-nodes.nix;
  name = config.networking.hostName;
  bootstrap = "kube-1";
in
{
  services.k3s = {
    enable = true;
    role = "server";
    clusterInit = name == bootstrap;
    serverAddr = lib.mkIf (name != bootstrap) "https://${nodes.${bootstrap}.ip}:6443";
    tokenFile = "/run/k3s-token/token";
    nodeIP = nodes.${name}.ip;
  };
}
