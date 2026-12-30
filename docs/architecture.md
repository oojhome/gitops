# Homelab architecture

## Goals

- Declarative, reproducible NixOS host and guest definitions.
- GitOps workflow in the `oojhome` GitHub org: PRs only, PR checks, protected `main`, conventional commits.
- Fast recovery: per-host disk images built in CI, plus deploy-rs for day-to-day VM updates.
- Kubernetes HA learning lab: 3 full QEMU VMs running k3s with embedded etcd.
- Proper secret management: encrypted secrets in git, never decrypted in CI.
- Move from the current NixOS-WSL/bootstrap environment to bare metal without a manual install process.

## Repository layout

| Repo | Purpose |
| --- | --- |
| `oojhome/gitops` | NixOS hosts/guests, QEMU VM images, disko disk configs, deploy-rs, image outputs, secret files (this repo) |
| `oojhome/k8s` | Flux CD cluster manifests, Helm releases, SOPS-encrypted secrets |
| `oojhome/containers` | Source for custom OCI images (Nix/dockerTools/nix2container or Dockerfiles); images are published to GHCR/Zot, not stored in git |
| `oojhome/iac` | OpenTofu/Terraform for GitHub org rulesets/settings, Cloudflare DNS, external resources |
| `oojhome/docs` | Zensical documentation site: getting started, bootstrapping, runbooks, architecture |
| `oojhome/.github` | Org profile, community health files, reusable workflows |

`dotfiles` stays personal (`ujaandas/dotfiles`).

## Compute topology

Start with the `homelab` physical host (hypervisor) and small full QEMU VMs for k3s:

- `kube-1`, `kube-2`, `kube-3`: full QEMU VMs running k3s server nodes with embedded etcd, combined control-plane/worker
- `ops`: full QEMU VM for pull-based deployment control (deploy-rs for the other VMs), monitoring, backups, local registry/cache
- `nas` (later): ZFS/Samba/NFS; consider host ZFS instead given weak hardware
- `media` (later): Jellyfin + *arr; iGPU passthrough decision needed
- `game` (later): Minecraft; persistent world volume
- `mesh` (later): NetBird control plane
- dev VMs: ephemeral full VMs for learning/experiments

Three VMs on one host is a Kubernetes HA *lab* (etcd quorum, drains, upgrades), not true HA against physical host failure. Stateless apps can be replicated; stateful pets get one instance plus backups unless a specific HA setup is worth it.

The current host is `homelab-wsl` (NixOS-WSL) and it hosts full VMs `kube-1/2/3` and `ops`; the `homelab` bare-metal configuration is kept for when the physical host exists.

## Virtualization

Use full QEMU VMs (`q35` + OVMF UEFI, qcow2 root disks) with `deploy-rs` as the guest update mechanism. The host builds base NixOS disk images and runs each VM from a persistent writable disk under `/var/lib/vms/<name>/`; host switches update base images but do not restart running VMs (`restartIfChanged = false`). `deploy-rs` owns guest NixOS closures with magic rollback. Kernel updates require a controlled VM reboot (rolling for k3s). Per-guest `sops-nix` decrypts the k3s token using each guest's own SSH host key.

## Application deployment model

Scheduled applications run on k3s as OCI containers:

- `oojhome/containers` builds and pushes OCI images (referenced by digest).
- `oojhome/k8s` holds Kubernetes manifests and Flux resources; merging to `main` lets Flux reconcile.
- `oojhome/gitops` owns only cluster/VM infrastructure and cluster credentials, not per-app VMs for normal workloads.

NixOS `containers.<name>` (systemd-nspawn) is **not** used for cluster workloads: it is tied to one host's NixOS config, and k3s cannot schedule or replicate it across nodes. It is only an option for simple single-host services.

HA expectations: stateless apps use replicated Deployments (2+ replicas) with topology spread/anti-affinity. Stateful apps need shared storage and backups; k3s local-path volumes are single-node only. Start with local-path for single-replica services; add shared storage (NFS/Longhorn) before calling stateful apps HA. Three full VMs on one physical host provide lab-level HA, not physical-host-failure HA. Pets (media/game/mesh/NAS) remain dedicated VMs or host services.

## Deployments and CI/CD

Two loops:

1. **NixOS / VM loop**
   - PRs run on GitHub-hosted runners: lint, format, evaluate flake outputs, conventional commits.
   - Do **not** run a self-hosted GitHub Actions runner while the repo is public: fork/PR workflows (even after approval) could target the host, and labels are not a security boundary. All GitHub workflows stay on GitHub-hosted runners.
   - On bare metal, deployment is a host-side pull loop (`system.autoUpgrade` or a systemd timer): resolve `main` to a commit SHA, build/switch that exact revision, log the SHA, serialize with a lock, and do not reboot automatically. During the WSL phase, use guarded manual `just bootstrap` / `just switch homelab-wsl` for bootstrap/recovery.
   - Full VM guests (`kube-1`, `kube-2`, `kube-3`, `ops`) are defined as `nixosConfigurations` and deployed via deploy-rs with magic rollback enabled. Host updates preserve previous generations; a controller inside the host cannot rescue a dead host, so recovery relies on previous boot generations, console access, and images.
2. **Kubernetes loop**
   - Flux CD in the k3s cluster watches `oojhome/k8s`.
   - Images built by `oojhome/containers` Actions are referenced by digest; Renovate/manual PR updates.
   - Secrets: SOPS/age in `oojhome/k8s`.

Images:

- Use disko disk configs per host/guest; build raw/qcow2 images in Actions (`config.system.build.diskoImagesScript` or NixOS image outputs) and publish GitHub Release assets with checksums (last N retained).
- Recovery images don't replace state backups; persistent data and host/cluster secret identities must be backed up separately.
- Identity strategy TBD: TPM2 sealing, recovery USB, or offline age key backup.

## Secrets

Preferred approach: `sops-nix` for NixOS + SOPS/age for Flux/Kubernetes, one toolchain and one admin workflow. `agenix` has nicer per-secret DX but is NixOS-only; keeping both agenix (host) and SOPS (K8s) is also acceptable. CI never decrypts secrets. Use separate recipients/keys for hosts and cluster.

Secrets live in `secrets/homelab.yaml` and use SOPS's native SSH-key age support. `.sops.yaml` lists raw `ssh-ed25519` recipients: the host key, admin `~/.ssh/id_ed25519`, and the `kube-1/2/3` guest host keys for the k3s token. `modules/secrets.nix` derives the ed25519 key path from `config.services.openssh.hostKeys` and sets `sops.age.sshKeyFile`; no key conversion and no dedicated `/var/lib/sops-nix` key is used. The admin key decrypts and rekeys secrets and must be backed up offline. Fresh or reset VMs generate new host keys, so enroll their public keys and run `sops updatekeys`; private keys are never baked into images.

## Registry and build cache

- Nix binary cache (e.g. attic/harmonia) is more useful than an OCI registry for this stack; keep an off-host copy.
- Custom OCI images: GHCR initially; optional local Zot mirror/pull-through cache later. Local registry is never the sole source of truth.
- GitHub Releases hold recovery images.

## Known issues / follow-ups

- OpenWrt package evaluation fails on Linux due to IFD in `nix-openwrt-imagebuilder`; skipped in `just check` and CI until fixed.
- `hosts/homelab` currently has a fallback root filesystem and copies `/etc/nixos/hardware-configuration.nix` on first switch; replace with committed disko/hardware config for image builds.
- Host SSH key backup and fresh-host enrollment procedure is documented in `docs/secrets-and-backups.md`; future hardware can add TPM2/offline recovery.
- Add bare-metal host-side pull-based deploy loop (resolve `main` SHA, build/switch, log); no self-hosted Actions runner.
- Add ops controller VM, NAS/media/game/mesh VMs. Flux bootstrap is automatic: `kube-1` applies the flake-pinned `k8s` bootstrap manifests on boot, Flux reconciles `clusters/homelab/apps`, and host bootstrap owns `flux-system`.
- Remove Dotfiles CI (done in `ujaandas/dotfiles`).
- `oojhome` is on GitHub Free; repository rulesets only apply to public repos, so `.github`, `gitops`, `iac`, `docs`, `k8s`, and `containers` are public. Protected-branch rules are declared for all six; `gitops` requires `checks` and `commits` status checks. Applying the newer iaC additions still requires an `admin:org` token.
