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

      hosts = lib.listToAttrs (map (name: lib.nameValuePair nodes.${name}.ip [ name ]) guests);
    };

    systemd = {
      services =
        lib.listToAttrs (
          map (
            name:
            let
              vm = nodes.${name};
              tap = "vm-${name}";
              vmDir = "${stateDir}/${name}";
              guest = self.nixosConfigurations.${name}.config;
              image = "${guest.system.build.image}/${guest.image.fileName}";
            in
            {
              name = "vm-${name}";
              value = {
                description = "VM '${name}'";
                wantedBy = [ "multi-user.target" ];
                after = [ "systemd-networkd.service" ];
                requires = [ "systemd-networkd.service" ];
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
                  ExecStartPre = [
                    "${pkgs.coreutils}/bin/cp --no-clobber --reflink=auto --sparse=always ${image} ${vmDir}/disk.qcow2"
                    "${pkgs.coreutils}/bin/chmod u+w ${vmDir}/disk.qcow2"
                    "${pkgs.coreutils}/bin/cp --no-clobber ${ovmf.variables} ${vmDir}/efi-vars.fd"
                    "${pkgs.coreutils}/bin/chmod 0600 ${vmDir}/efi-vars.fd"
                  ];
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
          ) guests
        )
        // lib.listToAttrs (
          map (name: {
            name = "vm-tap-${name}";
            value = {
              description = "Compatibility shim for VM '${name}' tap";
              wantedBy = [ "multi-user.target" ];
              before = [ "vm-${name}.service" ];
              after = [ "systemd-networkd.service" ];
              restartIfChanged = false;
              unitConfig.X-StopOnRemoval = false;
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = "${pkgs.coreutils}/bin/true";
                ExecStop = "${pkgs.coreutils}/bin/true";
              };
            };
          }) guests
        );

      network = {
        enable = true;

        netdevs = {
          virbr0.netdevConfig = {
            Name = "virbr0";
            Kind = "bridge";
          };
        }
        // lib.listToAttrs (
          map (name: {
            name = "vm-${name}";
            value = {
              netdevConfig = {
                Name = "vm-${name}";
                Kind = "tap";
              };
              tapConfig = {
                User = "vms";
                Group = "kvm";
              };
            };
          }) guests
        );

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
