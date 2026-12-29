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

    openwrt-imagebuilder.url = "github:astro/nix-openwrt-imagebuilder";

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
      wsl,
      ...
    }:
    let
      username = "ooj";
      systems = [ "x86_64-linux" ];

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
      nixosConfigurations.homelab = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = inputs // {
          inherit username;
        };
        modules = [
          dotfiles.inputs.home-manager.nixosModules.home-manager
          ./hosts/homelab
        ]
        ++ nixpkgs.lib.optional (builtins.pathExists ./hosts/homelab/hardware-configuration.nix) ./hosts/homelab/hardware-configuration.nix;
      };

      nixosConfigurations.homelab-wsl = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = inputs // {
          inherit username;
        };
        modules = [
          wsl.nixosModules.default
          dotfiles.inputs.home-manager.nixosModules.home-manager
          ./hosts/homelab-wsl
        ]
        ++ nixpkgs.lib.optional (builtins.pathExists ./hosts/homelab-wsl/hardware-configuration.nix) ./hosts/homelab-wsl/hardware-configuration.nix;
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
                cocogitto
                deadnix
                pkgs.deploy-rs
                git
                just
                just-formatter
                just-lsp
                nh
                nix-output-monitor
                nix-tree
                nixfmt-tree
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
      # Define homelab host "deployments" here
      deploy = {
        nodes = { };
      };
    };
}
