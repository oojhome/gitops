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

# Check formatting without modifying files
format-check:
    treefmt --ci --walk git

# Run all verification checks
ci: check lint format-check

# Switch the host (bootstrap/recovery only; prefer merging to main)
switch:
    @scripts/switch-host.sh

# Roll microvm guests one at a time (kube-2, kube-3, kube-1)
rollout-microvms:
    @scripts/rollout-microvms.sh

alias rollout := rollout-microvms

# Check commit messages follow Conventional Commits
commits range="origin/main..HEAD":
    cog check --ignore-merge-commits --ignore-fixup-commits {{range}}

# Edit encrypted guest secrets
edit-secrets file="secrets/homelab.yaml":
    @scripts/edit-secrets.sh {{file}}

# Refresh local kubeconfig from the bootstrap node
kubeconfig:
    @scripts/kubeconfig.sh

# Show cluster and Flux status
status:
    @scripts/status.sh

# Switch the host and wait for k3s and Flux to come up
bootstrap:
    @scripts/bootstrap.sh

# Update flake.lock dependencies other than the pinned k8s bootstrap snapshot
update:
    nix flake update nixpkgs comin disko dotfiles git-hooks microvm openwrt-imagebuilder sops-nix

# Refresh the k8s bootstrap manifest snapshot in flake.lock
update-k8s:
    nix flake update k8s

# Build a package (e.g. just build openwrt-ax3000t)
build target:
    nix build .#{{target}}

# Push an OpenWrt sysupgrade image to the router (see scripts/update-router.sh --help)
update-router host="root@ax3000t" *args:
    @scripts/update-router.sh "{{host}}" {{args}}

# Clean old Nix generations and garbage
clean:
    nh clean all
