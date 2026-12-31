# Agent guidance

## Repo

This is the NixOS homelab infrastructure repo, now at `oojhome/gitops` (migrated from `ujaandas/homelab`, which remains as a legacy remote). `dotfiles` remains a separate personal repo under `ujaandas`.

See `docs/architecture.md` for the full planned architecture and decisions.

## Ground rules

- This repo is Linux/NixOS only. Do not add macOS targets or CI runners.
- Commits must follow Conventional Commits. The repo uses `git-hooks.nix`; entering `nix develop` installs `nixfmt`, `statix`, `deadnix`, and the commit-msg hook.
- In the `oojhome` org, `main` is protected: changes go through PRs with required checks and no direct pushes. Use conventional PR titles and squash merges.
- Do not deploy manually except for bootstrap, recovery, or break-glass testing. Normal changes go through a PR and are pulled by comin on each host; `just switch <host>` and `just deploy <node>` remain manual break-glass paths. There is no self-hosted GitHub Actions runner because the repo is public.
- Never commit plaintext secrets. Host secrets are handled by `sops-nix` + SOPS/age; Kubernetes secrets will use SOPS/age with Flux. CI must never decrypt secrets.
- Keep shell out of Nix strings and Justfile recipes. Prefer native Nix options (e.g. `ExecStart`, `environment`); when shell is needed, keep local scripts beside the module that uses them via `writeShellApplication`/`builtins.readFile`, and put top-level/shared scripts in `scripts/`.
- Do not bake decrypted secrets or long-lived private keys into CI-built disk images.

## Current state

- `hosts/homelab` is the bare-metal NixOS host based on the `dotfiles` flake's `nixosModules.common` and `homeManagerModules.default`. It creates user `ooj` with `initialPassword = "password"`, enables SSH, nix-ld, containers, and home-manager CLI config.
- `hosts/homelab-wsl` imports `hosts/base.nix`, `modules/vm-host.nix`, and the NixOS-WSL module for the current WSL phase. It hosts three QEMU VMs `kube-1/2/3` for k3s (there is no bare-metal host yet). Never switch the WSL machine to plain `homelab` — that removes `/etc/wsl.conf`, systemd-in-WSL, WSL networking, and breaks the distro. Use `just bootstrap` or `just switch homelab-wsl` until bare metal exists.
- `just switch <host>` warns and prompts for confirmation, copies `/etc/nixos/hardware-configuration.nix` into `hosts/<host>/` on first run, and then runs `nh os switch .#<host>`. The underlying `scripts/switch-host.sh --no-prompt` is the unprompted primitive reserved for future automation. `just bootstrap` runs the guarded switch and waits for the k3s nodes, Flux, and `hello`; `just kubeconfig` fetches `~/.kube/homelab.yaml` from the bootstrap node; `just status` shows cluster health.
- `img/linksys-mx2000` is an OpenWrt image build. Its package evaluation currently fails on Linux due to an IFD issue in `nix-openwrt-imagebuilder`; `just check` and CI skip evaluating that package for now. `just build openwrt` is still present.
- `microvm.nix` has been removed from the flake and lock; no microVMs remain. `guests/inventory.nix` holds topology for all VMs: `kube-1/2/3` (static IPs `10.0.0.11–13`, 2 vCPU, 2560 MiB RAM, 8 GiB disk, `bootstrap` flag on kube nodes). `guests/base.nix` is the shared VM base (SSH admin key, no password auth, admin user `ooj`); `guests/vm.nix` defines the disk image (nixpkgs `disk-image.nix` + qemu-guest profile, OVMF UEFI, qcow2) and static `en*` network; `guests/k3s.nix` is the k3s role; `guests/k3s-bootstrap.nix` is imported only by `kube-1`. `flake.nix` keeps explicit `nixosConfigurations.kube-1/2/3` blocks (no mkSystem factory).
- `comin` (pinned flake input) is enabled for the hosts and kube guests via `modules/comin.nix`. It polls `https://github.com/oojhome/gitops.git` `main` every 60s and activates the matching `nixosConfigurations.<hostname>`; `main` uses `switch`, and `testing-<hostname>` branches use `test` (bootloader unchanged, so a reboot rolls back). The public repo needs no Git credentials; a private remote must use a sops-nix token path. `services.comin.hostname = "homelab-wsl"` is set on the WSL host because its flake attr differs from `networking.hostName`. The Prometheus exporter listens on `127.0.0.1`. Comin has no automatic post-deploy rollback yet: risky changes go through `testing-<hostname>` branches first; recovery on a bad `main` deploy is manual (new fix commit, console/boot menu, or out-of-tree generation recovery). Keep `deploy-rs` as the manual break-glass path.
- `modules/vm-host.nix` runs all QEMU VMs from inventory `nodes` (user `vms`, group `kvm`), creates `vm-<name>` taps on `virbr0`, configures NAT/firewall/systemd-networkd, copies each guest's `system.build.image` qcow2 to `/var/lib/vms/<name>/disk.qcow2` on first start, and sets `restartIfChanged = false` so host switches do not restart running VMs. Each VM is capped at `CPUQuota=150%`, `CPUWeight=50`, `IOWeight=50`, and `MemoryHigh=2800M` to leave CPU/RAM for Windows and the WSL host. Local helper scripts live in `modules/vm-host/`; `guests/k3s-bootstrap.sh` is local to the bootstrap module. Deleting `/var/lib/vms/<name>/` resets that VM from the current base image on next start (new host key). `kube-1/2/3` all run from their own writable disk/store with `nix-daemon`; the host no longer shares virtiofs or stages the k3s token. On WSL: `networking.nat.externalInterface = "eth0"`, forced `firewall.service`; guests match only `en*` for static network config and open k3s ports (2379/2380/6443/10250/10256 TCP, 8472 UDP).
- `guests/k3s.nix` enables k3s server with embedded etcd on `kube-1/2/3`; the node with `bootstrap = true` (`kube-1`) uses `clusterInit`, others join `https://10.0.0.11:6443`. Each k3s guest imports `sops-nix` + `modules/secrets.nix` and decrypts `sops.secrets.k3s_cluster_token` itself using its own `/etc/ssh/ssh_host_ed25519_key`; `tokenFile` is `config.sops.secrets.k3s_cluster_token.path` (`/run/secrets/k3s_cluster_token`). `restartUnits = [ "k3s.service" ]` restarts k3s when the secret changes.
- Flux bootstrap is NixOS-declarative: `flake.nix` pins `k8s` as a non-flake input (`github:oojhome/k8s`). `guests/k3s-bootstrap.nix` on `kube-1` waits for the local k3s API, applies pinned `gotk-components.yaml` with server-side apply, waits for the Flux CRDs to be Established, then applies `gotk-sync.yaml`. It re-applies on every boot with the stable `homelab-bootstrap` field manager (no marker, so partial installs heal). `k8s` root kustomization only includes `./apps`; Flux does not manage `flux-system`, avoiding dual ownership. Refresh `k8s` with `just update-k8s` (not `just update`) and switch the host to upgrade Flux.
- `sops-nix` is imported for both hosts and k3s guests. `secrets/homelab.yaml` uses SOPS native SSH-key age support. `.sops.yaml` lists raw `ssh-ed25519` recipients: `homelab` host key, admin `~/.ssh/id_ed25519`, and the current `kube-1/2/3` guest host keys. `modules/secrets.nix` derives the ed25519 key path from `config.services.openssh.hostKeys` and sets `sops.age.sshKeyFile` (no conversion, no `/var/lib/sops-nix` or `~/.config/sops/age` key). Edit with `just edit-secrets`. Fresh/reset k3s VM generates a new host key on its writable disk: collect the 3 `ssh-ed25519` lines, add them to `.sops.yaml`, run `sops updatekeys --yes secrets/homelab.yaml`, then `just deploy kube-1/2/3` so the new encrypted file reaches them. Back up the admin key offline (it can decrypt/rekey everything); guest host keys persist on VM disks. `secrets/homelab.yaml` also holds `flux_sops_age_key` (the cluster age private key); `kube-1`'s bootstrap service applies it as the `flux-system/sops-age` Secret for Flux SOPS decryption.
- `deploy-rs` is kept as the manual break-glass path with `deploy.nodes` for all three VMs (`kube-1/2/3`), using root SSH with `StrictHostKeyChecking=accept-new`, `autoRollback`, and `magicRollback`. `just deploy <node>` runs `deploy --skip-checks .#<node>` because default `nix flake check` builds the known-broken OpenWrt package. A one-time manual deploy seeds comin on existing VM disks; after that comin owns normal updates. Note `~/.ssh/known_hosts` is TOFU; resetting a VM disk generates a new host key and needs `ssh-keygen -R <ip>`. Kernel/bootloader updates land in `/boot` but neither comin nor deploy-rs reboots automatically; kube nodes need a rolling reboot for kernel changes.
- `.github/workflows/checks.yml` runs evaluation, lint/format, and commit-message checks on GitHub-hosted Linux runners with actions pinned by commit SHA; it does not yet build images or deploy. There is no deploy workflow. Dev shell includes `kubectl`, `fluxcd`, and `openssh`.
- `oojhome/containers` builds the `hello` image and pushes `ghcr.io/oojhome/hello-public` on `main`; `oojhome/k8s` holds pinned Flux v2.10.2 bootstrap manifests and a `hello` Deployment/Service (2 replicas with topology spread). The GHCR `hello` package must stay public so fresh nodes can pull it. Flux is healthy; `hello` runs across `kube-2`/`kube-3`.
- `AGENTS.md` and `docs/architecture.md` were added to preserve context for new OpenCode sessions on other machines.
- `oojhome/.github` holds the org profile + reusable `nix-checks` and `conventional-commits` workflows.
- `oojhome/iac` (OpenTofu) manages repo settings and rulesets for `.github`, `gitops`, `iac`, `docs`, `k8s`, and `containers`. `oojhome` is on GitHub Free, so rulesets only work on public repos: all six are public. Do not commit plaintext secrets. The docs/k8s/containers additions are merged in iac but still need `just apply` with an `admin:org` token.
- `main` protection on `gitops` requires PRs + `checks`/`commits` status checks (0 required approvals because solo org); the other repos have basic PR-only rulesets declared in iac. Use a branch + PR for changes, not direct pushes.
- Merging to `main` deploys via comin on each NixOS node within the poll interval. The `Deploy` workflow and self-hosted runner were removed because a public repo exposes the host to untrusted workflow code. WSL still uses guarded manual `just switch homelab-wsl` for initial bootstrap/recovery and `just deploy <vm>` as break-glass; existing guests need one manual `just deploy` to seed comin. Bare metal will use the same comin module once `hosts/homelab` has committed hardware/disko configuration.

## Commands

```sh
nix develop          # installs hooks; Linux only
just bootstrap       # guarded switch homelab-wsl + wait for nodes/Flux/hello
just kubeconfig      # fetch ~/.kube/homelab.yaml from bootstrap node
just status          # show nodes, Flux, and hello status
just check           # evaluates all NixOS configs and dev shell
just lint            # statix + deadnix + shellcheck
just format          # treefmt
just test            # check + lint
just switch homelab  # manually switch local host (prompts; bootstrap/recovery only)
just update          # update flake.lock inputs other than k8s
just update-k8s      # refresh pinned k8s Flux bootstrap manifests
just deploy kube-1   # manual break-glass VM deploy via deploy-rs (magic rollback)
just build openwrt   # build OpenWrt image
just commits         # conventional commit check for origin/main..HEAD
```

## Planned direction

- 3 QEMU VMs on the current `homelab-wsl` host running k3s (3 server nodes, embedded etcd) for learning Kubernetes HA; `hosts/homelab` is the future bare-metal definition.
- QEMU VMs with UEFI + qcow2 disks; comin handles normal NixOS updates and `deploy-rs` remains break-glass; no microvm.nix.
- Flux CD on k3s, manifests in a separate `oojhome/k8s` repo; SOPS/age for Kubernetes secrets.
- Application model: OCI images built from `oojhome/containers` and Kubernetes manifests/Flux in `oojhome/k8s`; merging to `main` lets Flux reconcile. Do not use NixOS `containers.*` for cluster workloads — they are single-host only and k3s cannot schedule or replicate them. Stateless apps use replicated Deployments with spread/anti-affinity; stateful apps need shared storage and backups (local-path is single-node only); pets stay dedicated VMs or host services.
- Comin runs on all NixOS nodes (including future bare metal) instead of a self-hosted Actions runner; keep all GitHub workflows on GitHub-hosted runners. Automatic rollback/liveness probes are upstream follow-up work (#59/#112).
- Build per-host images in GitHub Actions using disko; publish release artifacts with checksums. Host SSH/age identity must be provisioned separately (TPM2, recovery USB, or offline backup).
- Repos in `oojhome`: `gitops`, `k8s` (Flux + hello), `containers` (hello-public image), `docs`, `iac`, `.github`. `containers` holds image *definitions/source*, not image binaries; built images go to GHCR/Zot.
- `iac` uses OpenTofu/Terraform for GitHub org settings/rulesets, Cloudflare DNS, and backup buckets.
- NAS storage should live on the host (ZFS) unless a NAS VM with passed-through disks is explicitly chosen. Offsite backups are required.
- Media/game/mesh services are pets: dedicated VMs or host services with persistent volumes, not Kubernetes HA workloads; Jellyfin GPU passthrough is a separate decision.
