{
  config,
  lib,
  self,
  ...
}:
let
  network = import ../network.nix;
  guests = config.homelab.guests;
in
{
  options.homelab.guests = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Guest configurations hosted on this machine.";
  };

  config = {
    users.groups.kvm = { };

    microvm.vms = lib.genAttrs guests (name: {
      autostart = true;
      restartIfChanged = false;
      evaluatedConfig = self.nixosConfigurations.${name};
    });

    networking = {
      nat.internalInterfaces = [ "virbr0" ];

      hosts = lib.listToAttrs (
        map (name: lib.nameValuePair self.nixosConfigurations.${name}.config.homelab.vm.ip [ name ]) guests
      );
    };

    systemd = {
      services = lib.listToAttrs (
        map (
          name:
          let
            vm = self.nixosConfigurations.${name}.config.homelab.vm;
          in
          {
            name = "microvm@${name}";
            value.serviceConfig = {
              CPUQuota = "${toString vm.cpuQuota}%";
              CPUWeight = 50;
              IOWeight = 50;
              MemoryHigh = "${toString vm.memoryHigh}M";
            };
          }
        ) guests
      );

      network = {
        enable = true;

        netdevs.virbr0.netdevConfig = {
          Name = "virbr0";
          Kind = "bridge";
        };

        networks = {
          "20-vm-bridge" = {
            matchConfig.Name = "virbr0";
            addresses = [ { Address = "${network.gateway}/${toString network.prefixLength}"; } ];
            networkConfig.ConfigureWithoutCarrier = true;
          };

          "30-vm-taps" = {
            matchConfig.Name = "vm-*";
            networkConfig = {
              Bridge = "virbr0";
              LinkLocalAddressing = "no";
            };
            linkConfig.RequiredForOnline = "no";
          };
        };
      };
    };
  };
}
