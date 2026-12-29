{
  lib,
  pkgs,
  username,
  dotfiles,
  ...
}:
{
  imports = [
    dotfiles.nixosModules.common
  ]
  ++ lib.optional (builtins.pathExists ./hardware-configuration.nix) ./hardware-configuration.nix;

  system.stateVersion = "26.11";

  networking = {
    hostName = "homelab";
    # The WSL/Hyper-V kernel may lack xt_pkttype, which the iptables firewall
    # backend uses unconditionally. Use the native nftables firewall instead.
    nftables.enable = true;
  };

  boot = {
    loader = {
      systemd-boot.enable = lib.mkDefault true;
      efi.canTouchEfiVariables = lib.mkDefault true;
    };
    enableContainers = true;
  };

  virtualisation.containers.enable = true;

  # Fallback root filesystem so the flake can be evaluated without a host-specific
  # hardware-configuration.nix. `just switch` copies the real one on first switch.
  fileSystems."/" = lib.mkDefault {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };

  programs = {
    git.enable = true;
    nix-ld.enable = true;
  };

  services.openssh = {
    enable = true;
    openFirewall = true;
  };

  users.users.${username} = {
    isNormalUser = true;
    description = username;
    home = "/home/${username}";
    shell = pkgs.zsh;
    extraGroups = [ "wheel" ];
    initialPassword = "password";
  };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit username; };
    backupFileExtension = "bak";

    users.${username} = {
      imports = [ dotfiles.homeManagerModules.default ];
      home.stateVersion = "26.11";
    };
  };
}
