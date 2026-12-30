{
  lib,
  self,
  inventory,
  pkgs,
  ...
}:
let
  inherit (inventory) nodes;
  prefixLength = lib.last (lib.splitString "/" inventory.network.cidr);
  stateDir = "/var/lib/vms";
  qemu = lib.getExe' pkgs.qemu_kvm "qemu-system-x86_64";
  ovmf = pkgs.OVMFFull;
in
{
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
              name = "fullvm-${name}";
              value = {
                description = "Full VM '${name}'";
                wantedBy = [ "multi-user.target" ];
                after = [
                  "fullvm-tap-${name}.service"
                  "systemd-networkd.service"
                ];
                requires = [ "fullvm-tap-${name}.service" ];
                # deploy-rs owns guest updates; host switches must not reboot the VM.
                restartIfChanged = false;
                serviceConfig = {
                  Type = "simple";
                  User = "vms";
                  Group = "kvm";
                  Restart = "on-failure";
                  RestartSec = "5s";
                  StateDirectory = "vms/${name}";
                  StateDirectoryMode = "0750";
                };
                preStart = ''
                  if [ ! -e ${vmDir}/disk.qcow2 ]; then
                    ${pkgs.coreutils}/bin/cp --reflink=auto --sparse=always ${image} ${vmDir}/disk.qcow2
                    ${pkgs.coreutils}/bin/chmod u+w ${vmDir}/disk.qcow2
                  fi
                  if [ ! -e ${vmDir}/efi-vars.fd ]; then
                    ${pkgs.coreutils}/bin/install -m 0600 ${ovmf.variables} ${vmDir}/efi-vars.fd
                  fi
                '';
                script = ''
                  exec ${qemu} \
                    -name ${name} \
                    -machine q35,accel=kvm \
                    -cpu host \
                    -smp ${toString vm.vcpu} \
                    -m ${toString vm.mem}M \
                    -drive if=pflash,format=raw,readonly=on,file=${ovmf.firmware} \
                    -drive if=pflash,format=raw,file=${vmDir}/efi-vars.fd \
                    -drive file=${vmDir}/disk.qcow2,format=qcow2,if=virtio,discard=unmap \
                    -device virtio-rng-pci \
                    -device virtio-net-pci,netdev=net0,mac=${vm.mac} \
                    -netdev tap,id=net0,ifname=${tap},script=no,downscript=no \
                    -nographic
                '';
              };
            }

            {
              name = "fullvm-tap-${name}";
              value = {
                description = "Tap interface for full VM '${name}'";
                wantedBy = [ "multi-user.target" ];
                before = [ "fullvm-${name}.service" ];
                partOf = [ "fullvm-${name}.service" ];
                after = [ "systemd-networkd.service" ];
                serviceConfig = {
                  Type = "oneshot";
                  RemainAfterExit = true;
                };
                script = ''
                  ${pkgs.iproute2}/bin/ip link del ${tap} 2>/dev/null || true
                  ${pkgs.iproute2}/bin/ip tuntap add dev ${tap} mode tap user vms
                  ${pkgs.iproute2}/bin/ip link set ${tap} up
                '';
                preStop = ''
                  ${pkgs.iproute2}/bin/ip link del ${tap} 2>/dev/null || true
                '';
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
          addresses = [ { Address = "${inventory.network.gateway}/${prefixLength}"; } ];
          networkConfig.ConfigureWithoutCarrier = true;
        };

        "30-vm-taps" = {
          matchConfig.Name = "vm-*";
          networkConfig.Bridge = "virbr0";
        };
      };
    };
  };
}
