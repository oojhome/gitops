{
  lib,
  username,
  ...
}:
{
  imports = [
    ../base.nix
    ../../modules/vm-host.nix
  ];

  # WSL manages eth0 and resolv.conf itself; only NAT VM traffic leaving eth0.
  networking = {
    nat.externalInterface = "eth0";
    useDHCP = lib.mkForce false;
  };

  services.resolved.enable = lib.mkForce false;

  wsl = {
    enable = true;
    defaultUser = username;
    wslConf.network.generateHosts = false;
  };

  # The WSL host's networking.hostName is "homelab"; comin needs the flake attr.
  services.comin.hostname = "homelab-wsl";
}
