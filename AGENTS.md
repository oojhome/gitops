# Agent guidance

## Repo

This is the NixOS homelab infrastructure repo. It is being migrated from `ujaandas/homelab` to `oojhome/gitops` (or a similarly named org repo). `dotfiles` remains a separate personal repo under `ujaandas`.

See `docs/architecture.md` for the full planned architecture and decisions.

## Ground rules

- This repo is Linux/NixOS only. Do not add macOS targets or CI runners.
- Commits must follow Conventional Commits. The repo uses `git-hooks.nix`; entering `nix develop` installs `nixfmt`, `statix`, `deadnix`, and the commit-msg hook.
- In the `oojhome` org, `main` is protected: changes go through PRs with required checks and no direct pushes. Use conventional PR titles and squash merges.
- Never commit plaintext secrets. Host secrets are handled by NixOS secret tooling (currently leaning towards `sops-nix` + SOPS/age; `agenix` was considered for DX). Kubernetes secrets will use SOPS/age with Flux. CI must never decrypt secrets.
- Do not bake decrypted secrets or long-lived private keys into CI-built disk images.

## Current state

- `hosts/homelab` is a minimal NixOS host based on the `dotfiles` flake's `nixosModules.common` and `homeManagerModules.default`. It creates user `ooj` with `initialPassword = "password"`, enables SSH, nix-ld, containers, and home-manager CLI config.
- `just switch homelab` copies `/etc/nixos/hardware-configuration.nix` into `hosts/homelab/` on first run and then runs `nh os switch .#homelab`.
- `img/linksys-mx2000` is an OpenWrt image build. Its package evaluation currently fails on Linux due to an IFD issue in `nix-openwrt-imagebuilder`; `just check` and CI skip evaluating that package for now. `just build openwrt` is still present.
- `deploy-rs` is wired as a flake input and `checks` include `deployChecks`, but `deploy.nodes` is still empty.
- `.github/workflows/checks.yml` runs lint/format checks and commit-message checks on Linux; it does not yet build images or deploy.
- `AGENTS.md` and `docs/architecture.md` were added to preserve context for new OpenCode sessions on other machines.

## Commands

```sh
nix develop          # installs hooks; Linux only
just check           # evaluates homelab config and dev shell
just lint            # statix + deadnix
just format          # treefmt
just test            # check + lint
just switch homelab  # switch local host
just build openwrt   # build OpenWrt image
just commits         # conventional commit check for origin/main..HEAD
```

## Planned direction

- 3 microVMs on the `homelab` host running k3s (3 server nodes, embedded etcd) for learning Kubernetes HA.
- Microvm.nix (use `github:microvm-nix/microvm.nix`; no tagged releases — pin main in `flake.lock`).
- Flux CD on k3s, manifests in a separate `oojhome/k8s` repo; SOPS/age for Kubernetes secrets.
- Self-hosted GitHub Actions runner in an `ops` microVM for deployments on `main` only. Never run untrusted PRs on it.
- Build per-host images in GitHub Actions using disko; publish release artifacts with checksums. Host SSH/age identity must be provisioned separately (TPM2, recovery USB, or offline backup).
- Repos planned in `oojhome`: `gitops`, `k8s`, `containers`, `iac`, `docs`, `.github`. `containers` holds image *definitions/source*, not image binaries; built images go to GHCR/Zot.
- `iac` uses OpenTofu/Terraform for GitHub org settings/rulesets, Cloudflare DNS, and backup buckets.
- NAS storage should live on the host (ZFS) unless a NAS microVM with passed-through disks is explicitly chosen. Offsite backups are required.
- Media/game/mesh services are pets: dedicated microVMs or host services with persistent volumes, not Kubernetes HA workloads; Jellyfin GPU passthrough is a separate decision.
