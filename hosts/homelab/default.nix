{
  adminKey,
  inputs,
  pkgs,
  username,
  ...
}:
{
  imports = [
    inputs.dotfiles.nixosModules.common
    ../../modules/comin.nix
    ../../modules/nix-gc.nix
    ../../modules/microvm-host.nix
    inputs.microvm.nixosModules.host
    inputs.disko.nixosModules.disko
    ./disko.nix
  ];

  system.stateVersion = "26.11";
  networking.hostName = "homelab";
  time.timeZone = "UTC";

  homelab.guests = [
    "kube-1"
    "kube-2"
    "kube-3"
  ];

  boot.loader = {
    systemd-boot.enable = true;
    efi.efiSysMountPoint = "/boot";
    efi.canTouchEfiVariables = true;
  };

  programs = {
    git.enable = true;
    nix-ld.enable = true;
  };

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };

  services.resolved.enable = true;

  users.users.root.openssh.authorizedKeys.keys = [ adminKey ];

  users.users.${username} = {
    isNormalUser = true;
    description = username;
    home = "/home/${username}";
    shell = pkgs.zsh;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [ adminKey ];
  };

  security.sudo.wheelNeedsPassword = false;

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit username; };
    backupFileExtension = "bak";

    users.${username} = {
      imports = [ inputs.dotfiles.homeManagerModules.default ];
      home.stateVersion = "26.11";
    };
  };

  networking = {
    useNetworkd = true;
    useDHCP = false;
    nat = {
      enable = true;
      # Placeholder: change to the host's WAN interface name.
      externalInterface = "eno1";
    };
  };

  # Placeholder: change "eno1" to the host's WAN interface name.
  systemd.network.networks."10-wan" = {
    matchConfig.Name = "eno1";
    linkConfig.RequiredForOnline = "routable";
    networkConfig = {
      DHCP = "ipv4";
      IPv6AcceptRA = true;
    };
  };
}
