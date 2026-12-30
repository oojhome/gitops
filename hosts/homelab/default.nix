{
  imports = [
    ../base.nix
    ../../modules/microvm-host.nix
    ../../modules/fullvm-host.nix
  ];

  networking.nftables.enable = true;
  networking.useNetworkd = true;

  systemd.network.networks."10-wan" = {
    matchConfig.Name = [
      "en*"
      "eth*"
    ];
    networkConfig = {
      DHCP = "ipv4";
      IPv6AcceptRA = true;
    };
  };

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
}
