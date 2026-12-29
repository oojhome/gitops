set positional-arguments

# Show available recipes
default:
    @just --list

# Format all Nix files in the repository
format:
    treefmt --walk git

# Run static analysis and linting
lint:
    statix check
    deadnix --fail .

# Validate flake outputs (skip OpenWrt package until its evaluation is fixed)
check:
    nix eval .#nixosConfigurations.homelab.config.system.build.toplevel.drvPath
    nix eval .#nixosConfigurations.homelab-wsl.config.system.build.toplevel.drvPath
    nix eval .#devShells.x86_64-linux.default.drvPath

# Run all verification checks
test: check lint

# Switch the current host to a flake host configuration
switch host:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -f "hosts/$1/hardware-configuration.nix" ] && [ -f /etc/nixos/hardware-configuration.nix ]; then
      cp /etc/nixos/hardware-configuration.nix "hosts/$1/hardware-configuration.nix"
      git add "hosts/$1/hardware-configuration.nix"
    fi
    exec nh os switch ".#$1"

# Check commit messages follow Conventional Commits
commits range="origin/main..HEAD":
    cog check --ignore-merge-commits --ignore-fixup-commits {{range}}

# Update flake.lock dependencies
update:
    nix flake update

# Build a package (e.g. just build openwrt)
build target:
    nix build .#{{target}}

# Clean old Nix generations and garbage
clean:
    nh clean all
