{
  adminKey,
  config,
  inventory,
  lib,
  ...
}:
let
  name = config.networking.hostName;
  node = inventory.vms.${name};
  prefixLength = lib.last (lib.splitString "/" inventory.network.cidr);
in
{
  system.stateVersion = "26.11";
  time.timeZone = "UTC";

  boot.kernelParams = [ "console=ttyS0" ];

  image = {
    format = "qcow2";
    efiSupport = true;
  };

  virtualisation.diskSize = node.diskSize;

  networking.useDHCP = false;

  systemd.network = {
    enable = true;
    networks."20-lan" = {
      matchConfig.Name = "en*";
      networkConfig = {
        Address = [ "${node.ip}/${prefixLength}" ];
        Gateway = inventory.network.gateway;
        DNS = inventory.network.dns;
        DHCP = "no";
        IPv6AcceptRA = false;
      };
    };
  };

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };

  users.users.root.openssh.authorizedKeys.keys = [ adminKey ];
}
