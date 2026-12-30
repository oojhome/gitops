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
  microvm = {
    hypervisor = "qemu";
    inherit (node) vcpu mem;

    interfaces = [
      {
        type = "tap";
        id = "vm-${name}";
        inherit (node) mac;
      }
    ];

    shares = [
      {
        source = "/nix/store";
        mountPoint = "/nix/.ro-store";
        tag = "ro-store";
        proto = "virtiofs";
      }
    ];

    volumes = [
      {
        mountPoint = "/var";
        image = "var.img";
        size = node.diskSize;
      }
    ];
  };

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
