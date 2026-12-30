{
  imports = [
    ../base.nix
    ../../modules/microvm-host.nix
  ];

  networking.nftables.enable = true;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
}
