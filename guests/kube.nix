{ config, ... }:
let
  nodes = import ./kube-nodes.nix;
  node = nodes.${config.networking.hostName};
in
{
  microvm = {
    hypervisor = "qemu";
    vcpu = 2;
    mem = 1536;

    interfaces = [
      {
        type = "tap";
        id = "vm-${config.networking.hostName}";
        inherit (node) mac;
        tap.vhost = true;
      }
    ];

    shares = [
      {
        source = "/nix/store";
        mountPoint = "/nix/.ro-store";
        tag = "ro-store";
        proto = "virtiofs";
      }
      {
        source = "/run/secrets";
        mountPoint = "/run/host-secrets";
        tag = "host-secrets";
        proto = "virtiofs";
        readOnly = true;
      }
    ];

    volumes = [
      {
        mountPoint = "/var";
        image = "var.img";
        size = 4096;
      }
    ];
  };

  networking.useDHCP = false;

  systemd.network = {
    enable = true;
    networks."20-lan" = {
      matchConfig.Type = "ether";
      networkConfig = {
        Address = [ "${node.ip}/24" ];
        Gateway = "10.0.0.1";
        DNS = [
          "1.1.1.1"
          "8.8.8.8"
        ];
        DHCP = "no";
        IPv6AcceptRA = false;
      };
    };
  };
}
