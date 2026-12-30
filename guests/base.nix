{
  adminKey,
  username,
  ...
}:
{
  system.stateVersion = "26.11";
  time.timeZone = "UTC";

  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "prohibit-password";
    hostKeys = [
      {
        type = "ed25519";
        path = "/var/lib/ssh/ssh_host_ed25519_key";
      }
    ];
  };

  systemd.services.sshd-keygen.after = [ "var.mount" ];

  users.users.root.openssh.authorizedKeys.keys = [ adminKey ];

  users.users.${username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [ adminKey ];
  };

  security.sudo.wheelNeedsPassword = false;
}
