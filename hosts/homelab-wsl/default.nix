{
  username,
  ...
}:
{
  imports = [
    ../base.nix
    ../../modules/microvm-host.nix
  ];

  wsl = {
    enable = true;
    defaultUser = username;
    wslConf.network.generateHosts = false;
  };
}
