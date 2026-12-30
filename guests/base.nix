{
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

  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAt2m43iuLZ6DDQtzBKQNpI8BOoQC4gmnIeXxSiTpuCO ooj@nixos"
  ];

  users.users.${username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAt2m43iuLZ6DDQtzBKQNpI8BOoQC4gmnIeXxSiTpuCO ooj@nixos"
    ];
  };

  security.sudo.wheelNeedsPassword = false;
}
