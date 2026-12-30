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

    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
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
      microvm,
      openwrt-imagebuilder,
      sops-nix,
      wsl,
      ...
    }:
    let
      username = "ooj";
      system = "x86_64-linux";
      systems = [ system ];
      homelabHardware = ./hosts/homelab/hardware-configuration.nix;
      kubeNodes = import ./guests/kube-nodes.nix;

      forEachSystem = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      gitHooksFor =
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        git-hooks.lib.${system}.run {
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
            inherit username self;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            ./hosts/homelab
            microvm.nixosModules.host
          ]
          ++ nixpkgs.lib.optionals (builtins.pathExists homelabHardware) [ homelabHardware ]
          ++ nixpkgs.lib.optionals (!builtins.pathExists homelabHardware) [ ./hosts/homelab/fallback.nix ];
        };

        homelab-wsl = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit username self;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            microvm.nixosModules.host
            wsl.nixosModules.default
            ./hosts/homelab-wsl
          ];
        };

        kube-1 = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit username;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            microvm.nixosModules.microvm
            ./guests/base.nix
            ./guests/kube.nix
            ./guests/k3s.nix
            { networking.hostName = "kube-1"; }
          ];
        };

        kube-2 = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit username;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            microvm.nixosModules.microvm
            ./guests/base.nix
            ./guests/kube.nix
            ./guests/k3s.nix
            { networking.hostName = "kube-2"; }
          ];
        };

        kube-3 = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = inputs // {
            inherit username;
          };
          modules = [
            dotfiles.inputs.home-manager.nixosModules.home-manager
            sops-nix.nixosModules.sops
            microvm.nixosModules.microvm
            ./guests/base.nix
            ./guests/kube.nix
            ./guests/k3s.nix
            { networking.hostName = "kube-3"; }
          ];
        };
      };

      # Build packages or images
      packages = forEachSystem (pkgs: {
        openwrt = pkgs.callPackage ./img/linksys-mx2000 {
          inherit openwrt-imagebuilder;
        };
      });

      # Dev shell for dev machines and homelab nodes
      devShells = forEachSystem (
        pkgs:
        let
          hooks = gitHooksFor pkgs.stdenv.hostPlatform.system;
        in
        {
          default = pkgs.mkShell {
            packages =
              (with pkgs; [
                age
                cocogitto
                deadnix
                pkgs.deploy-rs
                gh
                git
                just
                just-formatter
                just-lsp
                nh
                nix-output-monitor
                nix-tree
                nixfmt-tree
                sops
                ssh-to-age
                statix
              ])
              ++ hooks.enabledPackages;
            inherit (hooks) shellHook;
          };
        }
      );

      # Checks to run during deployment
      checks = forEachSystem (
        pkgs:
        {
          pre-commit-check = gitHooksFor pkgs.stdenv.hostPlatform.system;
        }
        // deploy-rs.lib.${pkgs.stdenv.hostPlatform.system}.deployChecks self.deploy
      );

      # Formatting
      formatter = forEachSystem (pkgs: pkgs.nixfmt-tree);
    }
    // {
      # MicroVM deployments managed by deploy-rs
      deploy = {
        nodes = {
          kube-1 = {
            hostname = kubeNodes.kube-1.ip;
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
            hostname = kubeNodes.kube-2.ip;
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
            hostname = kubeNodes.kube-3.ip;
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
        };
      };
    };
}
