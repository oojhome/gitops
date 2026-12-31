{
  config,
  inventory,
  lib,
  ...
}:
let
  name = config.networking.hostName;
  node = inventory.nodes.${name};
  prefixLength = lib.last (lib.splitString "/" inventory.network.cidr);
in
{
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
}
