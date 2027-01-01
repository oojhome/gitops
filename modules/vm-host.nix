{
  config,
  lib,
  self,
  pkgs,
  ...
}:
let
  guests = config.homelab.guests;
  nodes = lib.listToAttrs (
    map (name: lib.nameValuePair name self.nixosConfigurations.${name}.config.homelab.vm) guests
  );
  firstNode =
    if guests == [ ] then
      {
        prefixLength = 24;
        gateway = "10.0.0.1";
      }
    else
      nodes.${builtins.head guests};
  inherit (firstNode) prefixLength;
  stateDir = "/var/lib/vms";
  qemu = lib.getExe' pkgs.qemu_kvm "qemu-system-x86_64";
  ovmf = pkgs.OVMFFull;

  prepareDisk = pkgs.writeShellApplication {
    name = "vm-prepare-disk";
    runtimeInputs = [ pkgs.coreutils ];
    text = builtins.readFile ./vm-host/prepare-disk.sh;
  };

  tapUp = pkgs.writeShellApplication {
    name = "vm-tap-up";
    runtimeInputs = [ pkgs.iproute2 ];
    text = builtins.readFile ./vm-host/tap-up.sh;
  };

  tapDown = pkgs.writeShellApplication {
    name = "vm-tap-down";
    runtimeInputs = [ pkgs.iproute2 ];
    text = builtins.readFile ./vm-host/tap-down.sh;
  };
in
{
  options.homelab.guests = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Guest configurations hosted on this machine.";
  };

  config = {
    users.groups.kvm = { };
    users.users.vms = {
      isSystemUser = true;
      group = "kvm";
    };

    networking = {
      nat = {
        enable = true;
        internalInterfaces = [ "virbr0" ];
      };

      extraHosts = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: node: "${node.ip} ${name}") nodes
      );
    };

    systemd = {
      services =
        lib.listToAttrs (
          lib.concatMap (
            name:
            let
              vm = nodes.${name};
              tap = "vm-${name}";
              vmDir = "${stateDir}/${name}";
              guest = self.nixosConfigurations.${name}.config;
              image = "${guest.system.build.image}/${guest.image.fileName}";
            in
            [
              {
                name = "vm-${name}";
                value = {
                  description = "VM '${name}'";
                  wantedBy = [ "multi-user.target" ];
                  after = [
                    "vm-tap-${name}.service"
                    "systemd-networkd.service"
                  ];
                  requires = [ "vm-tap-${name}.service" ];
                  restartIfChanged = false;
                  serviceConfig = {
                    Type = "simple";
                    User = "vms";
                    Group = "kvm";
                    Restart = "on-failure";
                    RestartSec = "5s";
                    StateDirectory = "vms/${name}";
                    StateDirectoryMode = "0750";
                    CPUQuota = "${toString vm.cpuQuota}%";
                    CPUWeight = 50;
                    IOWeight = 50;
                    MemoryHigh = "${toString vm.memoryHigh}M";
                    ExecStartPre = "${lib.getExe prepareDisk} ${image} ${vmDir} ${ovmf.variables}";
                    ExecStart = lib.concatStringsSep " " [
                      qemu
                      "-name"
                      name
                      "-machine"
                      "q35,accel=kvm"
                      "-cpu"
                      "host"
                      "-smp"
                      (toString vm.vcpu)
                      "-m"
                      "${toString vm.mem}M"
                      "-drive"
                      "if=pflash,format=raw,readonly=on,file=${ovmf.firmware}"
                      "-drive"
                      "if=pflash,format=raw,file=${vmDir}/efi-vars.fd"
                      "-drive"
                      "file=${vmDir}/disk.qcow2,format=qcow2,if=virtio,discard=unmap"
                      "-device"
                      "virtio-rng-pci"
                      "-device"
                      "virtio-net-pci,netdev=net0,mac=${vm.mac}"
                      "-netdev"
                      "tap,id=net0,ifname=${tap},script=no,downscript=no"
                      "-nographic"
                    ];
                  };
                };
              }

              {
                name = "vm-tap-${name}";
                value = {
                  description = "Tap interface for VM '${name}'";
                  wantedBy = [ "multi-user.target" ];
                  before = [ "vm-${name}.service" ];
                  partOf = [ "vm-${name}.service" ];
                  after = [ "systemd-networkd.service" ];
                  serviceConfig = {
                    Type = "oneshot";
                    RemainAfterExit = true;
                    ExecStart = "${lib.getExe tapUp} ${tap} vms";
                    ExecStop = "${lib.getExe tapDown} ${tap}";
                  };
                };
              }
            ]
          ) (lib.attrNames nodes)
        )
        // {
          # WSL masks firewall.service by default; forcing it loads the NAT rules needed by VMs.
          firewall.enable = lib.mkForce true;
        };

      network = {
        enable = true;

        netdevs.virbr0.netdevConfig = {
          Name = "virbr0";
          Kind = "bridge";
        };

        networks = {
          "20-vm-bridge" = {
            matchConfig.Name = "virbr0";
            addresses = [ { Address = "${firstNode.gateway}/${toString prefixLength}"; } ];
            networkConfig.ConfigureWithoutCarrier = true;
          };

          "30-vm-taps" = {
            matchConfig.Name = "vm-*";
            networkConfig.Bridge = "virbr0";
          };
        };
      };
    };
  };
}
