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
    shellcheck scripts/*.sh

# Validate flake outputs (skip OpenWrt package until its evaluation is fixed)
check:
    nix eval .#nixosConfigurations --apply 'builtins.mapAttrs (_: c: c.config.system.build.toplevel.drvPath)'
    nix eval .#devShells.x86_64-linux.default.drvPath

# Run all verification checks
test: check lint

# Switch the current host (bootstrap/recovery only; prefer merging to main)
switch host:
    @scripts/switch-host.sh {{host}}

# Check commit messages follow Conventional Commits
commits range="origin/main..HEAD":
    cog check --ignore-merge-commits --ignore-fixup-commits {{range}}

# Edit encrypted host secrets
edit-secrets file="secrets/homelab.yaml":
    @scripts/edit-secrets.sh {{file}}

# Refresh local kubeconfig from the bootstrap node
kubeconfig:
    @scripts/kubeconfig.sh

# Show cluster, Flux, and hello status
status:
    @scripts/status.sh

# Switch the WSL host and wait for k3s, Flux, and hello to come up
bootstrap:
    @scripts/bootstrap.sh

# Update flake.lock dependencies other than the pinned k8s bootstrap snapshot
update:
    nix flake update nixpkgs comin deploy-rs dotfiles git-hooks openwrt-imagebuilder sops-nix wsl

# Refresh the k8s bootstrap manifest snapshot in flake.lock
update-k8s:
    nix flake update k8s

# Deploy a VM with deploy-rs (skips flake checks due the known OpenWrt issue)
deploy target:
    deploy --skip-checks .#{{target}}

# Build a package (e.g. just build openwrt)
build target:
    nix build .#{{target}}

# Clean old Nix generations and garbage
clean:
    nh clean all
