{
  lib,
  username,
  ...
}:
{
  imports = [
    ../base.nix
    ../../modules/microvm-host.nix
    ../../modules/fullvm-host.nix
  ];

  # WSL manages eth0 and resolv.conf itself; only NAT microVM traffic leaving eth0.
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
}
