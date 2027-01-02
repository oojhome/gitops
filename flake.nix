{
  description = "Homelab infrastructure and OpenWrt images";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    comin = {
      url = "github:nlewo/comin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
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

    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    openwrt-imagebuilder.url = "github:astro/nix-openwrt-imagebuilder";

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      git-hooks,
      openwrt-imagebuilder,
      ...
    }:
    let
      username = "ooj";
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      adminKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAt2m43iuLZ6DDQtzBKQNpI8BOoQC4gmnIeXxSiTpuCO ooj@nixos";
      specialArgs = {
        inherit
          inputs
          self
          username
          adminKey
          ;
      };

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
          inherit system specialArgs;
          modules = [
            inputs.dotfiles.nixosModules.common
            inputs.dotfiles.inputs.home-manager.nixosModules.home-manager
            ./hosts/homelab
          ];
        };

        kube-1 = nixpkgs.lib.nixosSystem {
          inherit system specialArgs;
          modules = [ ./guests/kube-1.nix ];
        };

        kube-2 = nixpkgs.lib.nixosSystem {
          inherit system specialArgs;
          modules = [ ./guests/kube-2.nix ];
        };

        kube-3 = nixpkgs.lib.nixosSystem {
          inherit system specialArgs;
          modules = [ ./guests/kube-3.nix ];
        };
      };

      # Build packages or images
      packages.${system} = {
        openwrt-ax3000t = pkgs.callPackage ./packages/openwrt-ax3000t.nix {
          inherit openwrt-imagebuilder adminKey;
        };
      };

      # Dev shell for dev machines and homelab nodes
      devShells.${system}.default = pkgs.mkShell {
        packages =
          (with pkgs; [
            age
            cocogitto
            deadnix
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
            shellcheck
            sops
            statix
          ])
          ++ gitHooks.enabledPackages;
        inherit (gitHooks) shellHook;
      };

      # Checks
      checks.${system} = {
        pre-commit-check = gitHooks;
      };

      # Formatting
      formatter.${system} = pkgs.nixfmt-tree;
    };
}
