{
  description = "Homelab infrastructure and OpenWrt images";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    openwrt-imagebuilder.url = "github:astro/nix-openwrt-imagebuilder";
  };

  outputs =
    {
      self,
      nixpkgs,
      deploy-rs,
      openwrt-imagebuilder,
      ...
    }:
    let
      systems = [
        "aarch64-darwin"
        "x86_64-linux"
      ];

      forEachSystem = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      # Build packages or images
      packages = forEachSystem (
        pkgs:
        nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          openwrt = pkgs.callPackage ./img/linksys-mx2000 {
            inherit openwrt-imagebuilder;
          };
        }
      );

      # Dev shell for dev machines (e.g., macbook) AND actual homelab nodes
      devShells = forEachSystem (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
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
          ];
        };
      });

      # Checks to run during deployment
      checks = forEachSystem (
        pkgs: deploy-rs.lib.${pkgs.stdenv.hostPlatform.system}.deployChecks self.deploy
      );

      # Formatting
      formatter = forEachSystem (pkgs: pkgs.nixfmt-tree);
    }
    // {
      # Define homelab host "configs" here
      # nixosConfigurations = {};

      # Define homelab host "deployments" here
      deploy = {
        nodes = { };
      };
    };
}
