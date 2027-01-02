{
  config,
  inputs,
  lib,
  ...
}:
let
  network = import ../network.nix;
in
{
  imports = [ inputs.microvm.nixosModules.microvm ];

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
      description = "Persistent /var volume size in MiB.";
    };

    cpuQuota = lib.mkOption {
      type = lib.types.ints.positive;
      description = "CPU quota percentage.";
    };

    memoryHigh = lib.mkOption {
      type = lib.types.ints.positive;
      description = "MemoryHigh soft limit in MiB.";
    };
  };

  config = {
    microvm = {
      hypervisor = "qemu";
      vcpu = config.homelab.vm.vcpu;
      mem = config.homelab.vm.mem;
      balloon = true;

      interfaces = [
        {
          type = "tap";
          id = "vm-${config.networking.hostName}";
          mac = config.homelab.vm.mac;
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

      # /var persists k3s state (/var/lib/rancher/k3s) and /var/lib/nixos.
      # /etc persists SSH host keys and machine-id across restarts.
      volumes = [
        {
          image = "var.img";
          mountPoint = "/var";
          size = config.homelab.vm.diskSize;
          fsType = "ext4";
          autoCreate = true;
        }
        {
          image = "etc.img";
          mountPoint = "/etc";
          size = 64;
          fsType = "ext4";
          autoCreate = true;
        }
      ];
    };

    boot.kernelModules = [ "tun" ];

    networking.useDHCP = false;
    networking.useNetworkd = true;

    systemd.network = {
      enable = true;
      networks."20-lan" = {
        matchConfig.MACAddress = config.homelab.vm.mac;
        networkConfig = {
          Address = [ "${config.homelab.vm.ip}/${toString network.prefixLength}" ];
          Gateway = network.gateway;
          DNS = network.dns;
          DHCP = "no";
          IPv6AcceptRA = false;
        };
      };
    };
  };
}
