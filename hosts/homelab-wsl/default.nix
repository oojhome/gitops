{
  username,
  ...
}:
{
  imports = [
    ../base.nix
    ../../modules/microvm-host.nix
  ];

  networking.nat.externalInterface = "eth0";

  wsl = {
    enable = true;
    defaultUser = username;
    wslConf.network.generateHosts = false;
  };
}
