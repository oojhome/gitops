{
  adminKey,
  config,
  inputs,
  username,
  ...
}:
{
  imports = [
    inputs.sops-nix.nixosModules.sops
    ../modules/comin.nix
    ../modules/secrets.nix
    ../modules/vm.nix
  ];

  system.stateVersion = "26.11";
  time.timeZone = "UTC";

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };

  users.users.root.openssh.authorizedKeys.keys = [ adminKey ];

  users.users.${username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [ adminKey ];
  };

  security.sudo.wheelNeedsPassword = false;

  sops.secrets.k3s_cluster_token = {
    restartUnits = [ "k3s.service" ];
  };

  networking.firewall = {
    allowedTCPPorts = [
      2379
      2380
      6443
      10250
      10256
    ];
    allowedUDPPorts = [ 8472 ];
  };

  services.k3s = {
    enable = true;
    role = "server";
    tokenFile = config.sops.secrets.k3s_cluster_token.path;
    nodeIP = config.homelab.vm.ip;
  };
}
