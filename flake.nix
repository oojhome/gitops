{
  description = "Homelab infrastructure and OpenWrt images";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    dotfiles = {
      url = "github:ujaandas/dotfiles";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    k8s = {
      url = "github:oojhome/k8s";
      flake = false;
    };

    openwrt-imagebuilder.url = "github:astro/nix-openwrt-imagebuilder";

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    wsl = {
      url = "github:nix-community/NixOS-WSL/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      deploy-rs,
      dotfiles,
      git-hooks,
      openwrt-imagebuilder,
      sops-nix,
      wsl,
      ...
    }:
    let
      username = "ooj";
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      homelabHardware = ./hosts/homelab/hardware-configuration.nix;
      inventory = import ./guests/inventory.nix;
      adminKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAt2m43iuLZ6DDQtzBKQNpI8BOoQC4gmnIeXxSiTpuCO ooj@nixos";

      gitHooks = git-hooks.lib.${system}.run {
        src = ./.;
        hooks = {
          commit-msg = {
            enable = true;
            name = "conventional-commit";
            entry = "${pkgs.cocogitto}/bin/cog verify --ignore-merge-commits --ignore-fixup-commits --file";
            stages = [ "commit-msg" ];
          };
          deadnix.enable = true;
          nixfmt.enable = true;
          statix.enable = true;
        };
      };
    in
    {
      nixosConfigurations = {
        homelab = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit
              username
              self
              inventory
              adminKey
              ;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            ./hosts/homelab
          ]
          ++ nixpkgs.lib.optionals (builtins.pathExists homelabHardware) [ homelabHardware ]
          ++ nixpkgs.lib.optionals (!builtins.pathExists homelabHardware) [ ./hosts/homelab/fallback.nix ];
        };

        homelab-wsl = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit
              username
              self
              inventory
              adminKey
              ;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            wsl.nixosModules.default
            ./hosts/homelab-wsl
          ];
        };

        kube-1 = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit username inventory adminKey;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            "${nixpkgs.outPath}/nixos/modules/virtualisation/disk-image.nix"
            "${nixpkgs.outPath}/nixos/modules/profiles/qemu-guest.nix"
            ./guests/base.nix
            ./guests/fullvm.nix
            ./modules/secrets.nix
            ./guests/k3s.nix
            ./guests/k3s-bootstrap.nix
            { networking.hostName = "kube-1"; }
          ];
        };

        kube-2 = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit username inventory adminKey;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            "${nixpkgs.outPath}/nixos/modules/virtualisation/disk-image.nix"
            "${nixpkgs.outPath}/nixos/modules/profiles/qemu-guest.nix"
            ./guests/base.nix
            ./guests/fullvm.nix
            ./modules/secrets.nix
            ./guests/k3s.nix
            { networking.hostName = "kube-2"; }
          ];
        };

        kube-3 = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit username inventory adminKey;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            "${nixpkgs.outPath}/nixos/modules/virtualisation/disk-image.nix"
            "${nixpkgs.outPath}/nixos/modules/profiles/qemu-guest.nix"
            ./guests/base.nix
            ./guests/fullvm.nix
            ./modules/secrets.nix
            ./guests/k3s.nix
            { networking.hostName = "kube-3"; }
          ];
        };

        ops = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit username inventory adminKey;
          };
          modules = [
            "${nixpkgs.outPath}/nixos/modules/virtualisation/disk-image.nix"
            "${nixpkgs.outPath}/nixos/modules/profiles/qemu-guest.nix"
            ./guests/base.nix
            ./guests/fullvm.nix
            { networking.hostName = "ops"; }
          ];
        };
      };

      # Build packages or images
      packages.${system} = {
        openwrt = pkgs.callPackage ./img/linksys-mx2000 {
          inherit openwrt-imagebuilder;
        };
      };

      # Dev shell for dev machines and homelab nodes
      devShells.${system}.default = pkgs.mkShell {
        packages =
          (with pkgs; [
            age
            cocogitto
            deadnix
            pkgs.deploy-rs
            fluxcd
            gh
            git
            just
            just-formatter
            just-lsp
            kubectl
            nh
            nix-output-monitor
            nix-tree
            nixfmt-tree
            openssh
            sops
            statix
          ])
          ++ gitHooks.enabledPackages;
        inherit (gitHooks) shellHook;
      };

      # Checks to run during deployment
      checks.${system} = {
        pre-commit-check = gitHooks;
      }
      // deploy-rs.lib.${system}.deployChecks self.deploy;

      # Formatting
      formatter.${system} = pkgs.nixfmt-tree;
    }
    // {
      # Full VM deployments managed by deploy-rs
      deploy = {
        nodes = {
          kube-1 = {
            hostname = inventory.nodes.kube-1.ip;
            sshUser = "root";
            sshOpts = [
              "-o"
              "StrictHostKeyChecking=accept-new"
            ];
            autoRollback = true;
            magicRollback = true;
            profiles.system = {
              user = "root";
              path = deploy-rs.lib.${system}.activate.nixos self.nixosConfigurations.kube-1;
            };
          };

          kube-2 = {
            hostname = inventory.nodes.kube-2.ip;
            sshUser = "root";
            sshOpts = [
              "-o"
              "StrictHostKeyChecking=accept-new"
            ];
            autoRollback = true;
            magicRollback = true;
            profiles.system = {
              user = "root";
              path = deploy-rs.lib.${system}.activate.nixos self.nixosConfigurations.kube-2;
            };
          };

          kube-3 = {
            hostname = inventory.nodes.kube-3.ip;
            sshUser = "root";
            sshOpts = [
              "-o"
              "StrictHostKeyChecking=accept-new"
            ];
            autoRollback = true;
            magicRollback = true;
            profiles.system = {
              user = "root";
              path = deploy-rs.lib.${system}.activate.nixos self.nixosConfigurations.kube-3;
            };
          };

          ops = {
            hostname = inventory.nodes.ops.ip;
            sshUser = "root";
            sshOpts = [
              "-o"
              "StrictHostKeyChecking=accept-new"
            ];
            autoRollback = true;
            magicRollback = true;
            profiles.system = {
              user = "root";
              path = deploy-rs.lib.${system}.activate.nixos self.nixosConfigurations.ops;
            };
          };
        };
      };
    };
}
