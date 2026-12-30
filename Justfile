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
    nix eval .#nixosConfigurations.kube-1.config.system.build.toplevel.drvPath
    nix eval .#nixosConfigurations.kube-2.config.system.build.toplevel.drvPath
    nix eval .#nixosConfigurations.kube-3.config.system.build.toplevel.drvPath
    nix eval .#devShells.x86_64-linux.default.drvPath

# Run all verification checks
test: check lint

# Internal: apply a host configuration without prompting (used by future automation)
_switch host:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "$1" = "homelab" ] && [ ! -f "hosts/homelab/hardware-configuration.nix" ] && [ -f /etc/nixos/hardware-configuration.nix ]; then
      cp /etc/nixos/hardware-configuration.nix "hosts/homelab/hardware-configuration.nix"
      git add "hosts/homelab/hardware-configuration.nix"
    fi
    exec nh os switch ".#$1"

# Switch the current host (bootstrap/recovery only; prefer merging to main)
switch host:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "WARNING: manual deployment bypasses the reviewed GitOps workflow." >&2
    echo "Prefer merging to main. Use this only for bootstrap or recovery." >&2
    if ! read -r -p "Type 'yes' to switch '$1' manually: " answer || [ "$answer" != "yes" ]; then
      echo "Aborted." >&2
      exit 1
    fi
    exec just _switch "$1"

# Check commit messages follow Conventional Commits
commits range="origin/main..HEAD":
    cog check --ignore-merge-commits --ignore-fixup-commits {{range}}

# Edit encrypted host secrets
edit-secrets file="secrets/homelab.yaml":
    #!/usr/bin/env bash
    set -euo pipefail
    sops "{{file}}" || test $? -eq 200

# Update flake.lock dependencies
update:
    nix flake update

# Build a package (e.g. just build openwrt)
build target:
    nix build .#{{target}}

# Clean old Nix generations and garbage
clean:
    nh clean all
