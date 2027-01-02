{
  adminKey,
  inputs,
  lib,
  pkgs,
  username,
  ...
}:
{
  imports = [
    inputs.dotfiles.nixosModules.common
    ../../modules/comin.nix
    ../../modules/nix-gc.nix
    ../../modules/vm-host.nix
  ];

  system.stateVersion = "26.11";
  networking.hostName = "homelab-wsl";

  homelab.guests = [
    "kube-1"
    "kube-2"
    "kube-3"
  ];

  boot.enableContainers = true;
  virtualisation.containers.enable = true;

  programs = {
    git.enable = true;
    nix-ld.enable = true;
  };

  # Host builds include the three VM disk images. Building them in parallel
  # with the running VMs spikes CPU and memory enough to kill WSL.
  nix.settings = {
    max-jobs = 1;
    cores = 1;
  };

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };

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

  # WSL manages eth0 and resolv.conf itself; only NAT VM traffic leaving eth0.
  networking = {
    nat.externalInterface = "eth0";
    useDHCP = lib.mkForce false;
  };

  services.resolved.enable = lib.mkForce false;

  # WSL masks firewall.service by default; force it so NAT rules load for VMs.
  systemd.services.firewall.enable = lib.mkForce true;

  wsl = {
    enable = true;
    defaultUser = username;
    wslConf.network.generateHosts = false;
  };
}
