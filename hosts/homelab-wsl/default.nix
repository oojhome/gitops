{
  lib,
  username,
  ...
}:
{
  imports = [
    ../homelab
  ];

  wsl = {
    enable = true;
    defaultUser = username;
  };

  # WSL uses its own kernel, bootloader, and root filesystem.
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.loader.efi.canTouchEfiVariables = lib.mkForce false;
  fileSystems = lib.mkForce { };
  networking.nftables.enable = lib.mkForce false;
}
