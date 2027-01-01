{
  config,
  lib,
  modulesPath,
  ...
}:
{
  imports = [
    "${modulesPath}/profiles/qemu-guest.nix"
    "${modulesPath}/virtualisation/disk-image.nix"
  ];

  options.homelab.vm = {
    ip = lib.mkOption {
      type = lib.types.str;
      description = "Static IPv4 address for the guest.";
    };

    mac = lib.mkOption {
      type = lib.types.str;
      description = "MAC address for the guest network interface.";
    };

    vcpu = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Number of virtual CPUs.";
    };

    mem = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Guest memory in MiB.";
    };

    diskSize = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Disk image size in MiB.";
    };

    cpuQuota = lib.mkOption {
      type = lib.types.ints.positive;
      description = "CPU quota percentage.";
    };

    memoryHigh = lib.mkOption {
      type = lib.types.ints.positive;
      description = "MemoryHigh soft limit in MiB.";
    };

    prefixLength = lib.mkOption {
      type = lib.types.ints.between 0 32;
      default = 24;
      description = "IPv4 prefix length.";
    };

    gateway = lib.mkOption {
      type = lib.types.str;
      default = "10.0.0.1";
      description = "Default IPv4 gateway.";
    };

    dns = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "1.1.1.1"
        "8.8.8.8"
      ];
      description = "DNS servers.";
    };
  };

  config = {
    boot.kernelParams = [ "console=ttyS0" ];

    image = {
      format = "qcow2";
      efiSupport = true;
    };

    virtualisation.diskSize = config.homelab.vm.diskSize;

    networking.useDHCP = false;

    systemd.network = {
      enable = true;
      networks."20-lan" = {
        matchConfig.Name = "en*";
        networkConfig = {
          Address = [ "${config.homelab.vm.ip}/${toString config.homelab.vm.prefixLength}" ];
          Gateway = config.homelab.vm.gateway;
          DNS = config.homelab.vm.dns;
          DHCP = "no";
          IPv6AcceptRA = false;
        };
      };
    };
  };
}
