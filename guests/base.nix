{
  adminKey,
  username,
  ...
}:
{
  imports = [ ../modules/comin.nix ];

  environment.etc."homelab-comin-test".text = "ok";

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
}
