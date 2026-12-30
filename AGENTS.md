# Agent guidance

## Repo

This is the NixOS homelab infrastructure repo, now at `oojhome/gitops` (migrated from `ujaandas/homelab`, which remains as a legacy remote). `dotfiles` remains a separate personal repo under `ujaandas`.

See `docs/architecture.md` for the full planned architecture and decisions.

## Ground rules

- This repo is Linux/NixOS only. Do not add macOS targets or CI runners.
- Commits must follow Conventional Commits. The repo uses `git-hooks.nix`; entering `nix develop` installs `nixfmt`, `statix`, `deadnix`, and the commit-msg hook.
- In the `oojhome` org, `main` is protected: changes go through PRs with required checks and no direct pushes. Use conventional PR titles and squash merges.
- Do not deploy manually except for bootstrap or recovery. `just switch <host>` warns and requires confirmation; all changes should go through a PR. There is no self-hosted GitHub Actions runner because the repo is public; bare-metal auto-deploy will be host-side pull-based.
- Never commit plaintext secrets. Host secrets are handled by NixOS secret tooling (currently leaning towards `sops-nix` + SOPS/age; `agenix` was considered for DX). Kubernetes secrets will use SOPS/age with Flux. CI must never decrypt secrets.
- Do not bake decrypted secrets or long-lived private keys into CI-built disk images.

## Current state

- `hosts/homelab` is the bare-metal NixOS host based on the `dotfiles` flake's `nixosModules.common` and `homeManagerModules.default`. It creates user `ooj` with `initialPassword = "password"`, enables SSH, nix-ld, containers, and home-manager CLI config.
- `hosts/homelab-wsl` imports `hosts/base.nix`, `modules/microvm-host.nix`, and the NixOS-WSL module for the current WSL phase. It currently hosts the `kube-1/2/3` microVMs (there is no bare-metal host yet). Never switch the WSL machine to plain `homelab` — that removes `/etc/wsl.conf`, systemd-in-WSL, WSL networking, and breaks the distro. Use `just switch homelab-wsl` until bare metal exists.
- `just switch <host>` warns and prompts for confirmation, copies `/etc/nixos/hardware-configuration.nix` into `hosts/<host>/` on first run, and then runs `nh os switch .#<host>`. The internal `_switch` recipe is the unprompted primitive reserved for future automation.
- `img/linksys-mx2000` is an OpenWrt image build. Its package evaluation currently fails on Linux due to an IFD issue in `nix-openwrt-imagebuilder`; `just check` and CI skip evaluating that package for now. `just build openwrt` is still present.
- `microvm.nix` is wired as a flake input. `guests/base.nix` + `guests/kube.nix` define `kube-1`, `kube-2`, and `kube-3` microVM configs (qemu, static IPs 10.0.0.11–13 on host bridge `virbr0`), and `modules/microvm-host.nix` adds the host microvm module, bridge, and NAT on both `hosts/homelab` and `hosts/homelab-wsl`. On WSL: `networking.nat.externalInterface = "eth0"` avoids masquerading inter-VM traffic, `firewall.service` is force-enabled (WSL masks it), `vhost-net` is disabled, and the k3s token is staged as a regular file under `/run/k3s-token` before microVM virtiofsd starts. Guests match only `en*` for their static network config so CNI veths are not touched, and open k3s ports (2379/2380/6443/10250/10256 TCP, 8472 UDP).
- `guests/k3s.nix` enables k3s server with embedded etcd on all three guests; `kube-1` uses `clusterInit`, others join `https://10.0.0.11:6443`. The cluster token comes from host `sops.secrets.k3s_cluster_token` (path `/run/k3s-token/token`) with only `/run/k3s-token` mounted read-only into guests at `/run/k3s-token`.
- `deploy-rs` has `deploy.nodes` for `kube-1`/`kube-2`/`kube-3` using root SSH and magic rollback; guest authorized keys use the admin user key. Deploy-rs has not been exercised yet (host rebuilds currently restart guests via the host).
- `sops-nix` is imported for both hosts. Host secrets are encrypted in `secrets/homelab.yaml` using SOPS's native SSH-key age support; `.sops.yaml` lists the raw host and admin `ssh-ed25519` public keys. `modules/secrets.nix` uses `sops.age.sshKeyFile = "/etc/ssh/ssh_host_ed25519_key"` and disables GPG/derived-key import; there is no `/var/lib/sops-nix` or `~/.config/sops/age` key. Edit with `just edit-secrets` (`sops` auto-uses `~/.ssh/id_ed25519`). The host SSH key is a bootstrap identity and must be backed up/provisioned separately.
- `.github/workflows/checks.yml` runs lint/format checks and commit-message checks on GitHub-hosted Linux runners; it does not yet build images or deploy. There is no deploy workflow.
- `oojhome/containers` builds the `hello` image and pushes `ghcr.io/oojhome/hello-public` on `main`; `oojhome/k8s` holds pinned Flux v2.10.2 bootstrap manifests and a `hello` Deployment/Service. Flux bootstrap is a one-time `kubectl apply` (see `k8s/README.md`); the GHCR `hello` package must be public so fresh nodes can pull it.
- `AGENTS.md` and `docs/architecture.md` were added to preserve context for new OpenCode sessions on other machines.
- `oojhome/.github` holds the org profile + reusable `nix-checks` and `conventional-commits` workflows.
- `oojhome/iac` (OpenTofu) manages repo settings and rulesets for `.github`, `gitops`, `iac`, `docs`, `k8s`, and `containers`. `oojhome` is on GitHub Free, so rulesets only work on public repos: all six are public. Do not commit plaintext secrets. The docs/k8s/containers additions are merged in iac but still need `just apply` with an `admin:org` token.
- `main` protection on `gitops` requires PRs + `checks`/`commits` status checks (0 required approvals because solo org); the other repos have basic PR-only rulesets declared in iac. Use a branch + PR for changes, not direct pushes.
- Merging to `main` does not deploy automatically yet. The `Deploy` workflow and self-hosted runner were removed because a public repo exposes the host to untrusted workflow code. WSL uses guarded manual `just switch homelab-wsl`; planned bare-metal deployment is a host-side pull loop (resolve `main` to a SHA, rebuild/switch, log) with `deploy-rs` for microVM guests later.

## Commands

```sh
nix develop          # installs hooks; Linux only
just check           # evaluates homelab config and dev shell
just lint            # statix + deadnix
just format          # treefmt
just test            # check + lint
just switch homelab  # manually switch local host (prompts; bootstrap/recovery only)
just build openwrt   # build OpenWrt image
just commits         # conventional commit check for origin/main..HEAD
```

## Planned direction

- 3 microVMs on the current `homelab-wsl` host running k3s (3 server nodes, embedded etcd) for learning Kubernetes HA; `hosts/homelab` is the future bare-metal definition.
- Microvm.nix (use `github:microvm-nix/microvm.nix`; no tagged releases — pin main in `flake.lock`).
- Flux CD on k3s, manifests in a separate `oojhome/k8s` repo; SOPS/age for Kubernetes secrets.
- Application model: OCI images built from `oojhome/containers` and Kubernetes manifests/Flux in `oojhome/k8s`; merging to `main` lets Flux reconcile. Do not use NixOS `containers.*` for cluster workloads — they are single-host only and k3s cannot schedule or replicate them. Stateless apps use replicated Deployments with spread/anti-affinity; stateful apps need shared storage and backups (local-path is single-node only); pets stay dedicated microVMs or host services.
- Host-side pull-based deployment on bare metal (resolve `main` to a commit SHA, rebuild/switch, log) instead of a self-hosted Actions runner. Later the `ops` microVM can run `deploy-rs` for microVM guests; keep all GitHub workflows on GitHub-hosted runners.
- Build per-host images in GitHub Actions using disko; publish release artifacts with checksums. Host SSH/age identity must be provisioned separately (TPM2, recovery USB, or offline backup).
- Repos in `oojhome`: `gitops`, `k8s` (Flux + hello), `containers` (hello-public image), `docs`, `iac`, `.github`. `containers` holds image *definitions/source*, not image binaries; built images go to GHCR/Zot.
- `iac` uses OpenTofu/Terraform for GitHub org settings/rulesets, Cloudflare DNS, and backup buckets.
- NAS storage should live on the host (ZFS) unless a NAS microVM with passed-through disks is explicitly chosen. Offsite backups are required.
- Media/game/mesh services are pets: dedicated microVMs or host services with persistent volumes, not Kubernetes HA workloads; Jellyfin GPU passthrough is a separate decision.
