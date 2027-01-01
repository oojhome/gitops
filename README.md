# homelab

Nix flake for my homelab infrastructure and OpenWrt images.

The previous homelab configuration is preserved on the `archive` branch.

## Layout

- `.github/workflows/`: CI checks
- `hosts/homelab-wsl/default.nix`: the only NixOS host configuration; it imports the dotfiles common module, home-manager, NixOS-WSL, comin, and the VM host module
- `guests/kube.nix`: k3s guest baseline (SSH/admin/sudo, comin, sops-nix, secrets, firewall, k3s server)
- `guests/kube-1.nix`, `guests/kube-2.nix`, `guests/kube-3.nix`: explicit node definitions with hostname and `homelab.vm` settings
- `guests/k3s-bootstrap.nix`: declarative Flux bootstrap for `kube-1`
- `modules/vm.nix`: typed `homelab.vm` guest/host contract, qcow2/UEFI disk image, and static network configuration
- `modules/vm-host.nix`: flat host VM module defining `homelab.guests`, TAP netdevs, networking, and QEMU services
- `modules/comin.nix`, `modules/secrets.nix`: shared comin and sops-nix configuration
- `scripts/`: operator-only scripts used by `just` and CI
- `packages/linksys-mx2000.nix`: OpenWrt image definition for the Linksys MX2000
- `flake.nix`: explicit `nixosConfigurations` for `homelab-wsl`, `kube-1`, `kube-2`, and `kube-3`, packages, dev shell, checks, formatter
- `Justfile`: common tasks

## Topology

`homelab-wsl` is a NixOS-WSL host that runs three QEMU VMs (`kube-1`, `kube-2`, `kube-3`) with UEFI and qcow2 disks. The VMs form a three-node k3s cluster with embedded etcd.

Each guest declares its own `homelab.vm` options explicitly:

- `kube-1`: `10.0.0.11`, MAC `02:00:00:00:00:11`, 2 vCPU, 2560 MiB RAM, 8192 MiB disk, `clusterInit = true`, Flux bootstrap
- `kube-2`: `10.0.0.12`, MAC `02:00:00:00:00:12`, 2 vCPU, 2560 MiB RAM, 8192 MiB disk, joins `https://10.0.0.11:6443`
- `kube-3`: `10.0.0.13`, MAC `02:00:00:00:00:13`, 2 vCPU, 2560 MiB RAM, 8192 MiB disk, joins `https://10.0.0.11:6443`

`homelab.guests` on the host is the explicit list of guest configurations hosted there. The host reads each guest's `config.homelab.vm` from `self.nixosConfigurations.<name>`.

## Commands

Run inside the dev shell (`nix develop`):

| Command | Purpose |
|---|---|
| `just` | List recipes |
| `just bootstrap` | Switch `homelab-wsl` (prompts) and wait for 3 Ready nodes and Flux |
| `just kubeconfig` | Fetch `~/.kube/homelab.yaml` from `kube-1` and rewrite the API server to `10.0.0.11:6443` |
| `just status` | Show nodes, Flux pods, and Flux kustomizations |
| `just format` | Format all Nix files |
| `just format-check` | Check formatting without modifying files |
| `just lint` | Run `statix`, `deadnix`, and `shellcheck scripts/*.sh` |
| `just check` | Evaluate all NixOS configurations and the dev shell (skips the OpenWrt package IFD path) |
| `just ci` | Run `check`, `lint`, and `format-check` |
| `just commits` | Check commit messages follow Conventional Commits |
| `just edit-secrets` | Edit encrypted secrets with SOPS (uses `~/.ssh/id_ed25519`) |
| `just switch` | Manually switch `homelab-wsl`; bootstrap/recovery only, prompts for confirmation |
| `just update` | Update `flake.lock` inputs other than the pinned `k8s` snapshot |
| `just update-k8s` | Refresh the pinned `k8s` manifests in `flake.lock` |
| `just build <target>` | Build a flake package (e.g. `just build openwrt`) |
| `just clean` | Clean old Nix generations and garbage |

There is no `deploy-rs` or Colmena integration. Manual recovery for a guest uses the standard NixOS remote switch path:

```sh
nixos-rebuild switch --flake .#kube-1 --target-host root@kube-1
```

The host is recovered with `just switch` or an equivalent local `nixos-rebuild`. Normal changes go through a PR and comin.

## Fresh machine

1. Enable flakes for the current shell:

   ```sh
   export NIX_CONFIG="experimental-features = nix-command flakes"
   ```

2. Clone the repo (HTTPS works before SSH keys are set up):

   ```sh
   nix shell nixpkgs#git
   git clone https://github.com/oojhome/gitops.git ~/gitops
   exit
   ```

3. Enter the dev shell (this installs the git hooks):

   ```sh
   cd ~/gitops
   nix develop
   ```

4. Start the host and its VMs:

   ```sh
   just switch
   ```

   `just switch` prompts for confirmation. `just bootstrap` runs the same guarded switch and then waits for the cluster.

5. On a fresh cluster, the new k3s VMs generate their own SSH host keys, so they cannot decrypt the k3s token until those keys are enrolled in SOPS:

   ```sh
   for h in kube-1 kube-2 kube-3; do
     ssh -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no root@$h \
       cat /etc/ssh/ssh_host_ed25519_key.pub
   done
   ```

   Add those `ssh-ed25519` lines to `.sops.yaml`, then rule them into the secret:

   ```sh
   sops updatekeys secrets/homelab.yaml
   ```

   Commit the updated `.sops.yaml` and `secrets/homelab.yaml` through the normal PR flow. comin on each guest picks up the new closure; no deploy step is required.

6. Refresh kubeconfig and inspect:

   ```sh
   just kubeconfig
   export KUBECONFIG="$HOME/.kube/homelab.yaml"
   just status
   ```

## Deployment

There is no self-hosted GitHub Actions runner. All workflows use GitHub-hosted runners; a self-hosted runner on this public repository would expose the homelab host to untrusted workflow code.

Normal NixOS updates are pull-based via comin on `homelab-wsl` and all kube guests:

- comin polls `https://github.com/oojhome/gitops.git` `main` every 60s and applies the matching `nixosConfigurations.<hostname>`.
- Push risky changes to a `testing-<hostname>` branch (e.g. `testing-kube-1`); comin applies it with `switch-to-configuration test`, leaving the bootloader untouched so a reboot returns to the previous generation.
- Merge to `main` for normal rollout. `main` uses `switch`.
- Kernel/bootloader changes are staged and need a controlled reboot; comin does not reboot automatically.

Comin has no automatic post-deploy rollback. If `main` leaves a node unhealthy, recover with a fix commit, console/boot menu or previous generation, or the manual remote switch command above. There is no `deploy-rs` or Colmena.

### VM host behavior

- Each VM runs from its own writable disk and Nix store under `/var/lib/vms/<name>/`.
- VM disks are copy-once. On first start, the host copies the guest qcow2 image into `/var/lib/vms/<name>/disk.qcow2` with `cp --no-clobber --reflink=auto --sparse=always` and seeds `efi-vars.fd` the same way. Later host switches build a new base image but do not replace existing VM disks.
- Deleting `/var/lib/vms/<name>/` resets that VM from the current base image on its next start. The VM generates a new SSH host key, so re-enroll its public key in `.sops.yaml` and run `sops updatekeys secrets/homelab.yaml` if it is a k3s node.
- `vm-*` services set `restartIfChanged = false`, so host switches do not restart running VMs.
- Each VM has `CPUQuota=150%`, `CPUWeight=50`, `IOWeight=50`, and `MemoryHigh=2800M`. `MemoryHigh` is a soft throttle, not a hard kill limit, to leave CPU/RAM for the WSL host and Windows.
- TAP devices are created declaratively with `systemd.network.netdevs` (`Kind = "tap"`, `tapConfig.User = "vms"`, `tapConfig.Group = "kvm"`). Networking, NAT, and `networking.hosts` are configured by `modules/vm-host.nix`.
- The NixOS modules contain no runtime shell scripts. Disk seeding uses direct `ExecStartPre` commands; Flux bootstrap uses k3s manifests and a sops template. Only operator scripts live in `scripts/`.

### Flux bootstrap

`kube-1` imports `guests/k3s-bootstrap.nix`. It uses `services.k3s.manifests` to place pinned `gotk-components.yaml` and `gotk-sync.yaml` from the `k8s` flake input in the k3s manifests directory. A `sops.templates` render provides the `flux-system/sops-age` Secret YAML, symlinked into the manifests directory with tmpfiles. Numeric names keep ordering: components, namespace, and CRDs (`00-gotk-components.yaml`) precede the sops secret (`01-sops-age.yaml`), which precedes sync (`02-gotk-sync.yaml`).

The `k8s` input is pinned in `flake.lock`; refresh it with `just update-k8s` (not `just update`). Kubernetes apps are GitOps: images are built by `oojhome/containers` and pushed to GHCR, manifests live in `oojhome/k8s`, and Flux reconciles the apps path on `main`. Flux does not manage `flux-system`, so there is only one owner.

## Secrets

Secrets are managed with `sops-nix` and encrypted in `secrets/homelab.yaml` using SOPS native SSH-key age support. Only the k3s guests import sops-nix; `homelab-wsl` has no host secrets and no sops wiring.

`.sops.yaml` lists these raw SSH public-key recipients:

- the admin user's SSH Ed25519 key (`~/.ssh/id_ed25519.pub`) for editing secrets locally;
- the `kube-1/2/3` guest SSH Ed25519 keys for decrypting secrets inside each VM.

`modules/secrets.nix` derives the ed25519 host key path from `config.services.openssh.hostKeys` and passes it to `sops.age.sshKeyFile`; there is no key conversion and no `/var/lib/sops-nix` age key. Each k3s VM decrypts `k3s_cluster_token` and `flux_sops_age_key` itself with its own `/etc/ssh/ssh_host_ed25519_key`.

`secrets/homelab.yaml` holds:

- `k3s_cluster_token`: shared k3s cluster token;
- `flux_sops_age_key`: cluster age key used by Flux for SOPS-encrypted Kubernetes secrets.

`flux_sops_age_key` is stored as a single-line age key so the sops template renders a valid Secret YAML manifest. `kube-1` renders it into `flux-system/sops-age`.

comin reads the public `gitops` repo over HTTPS and needs no Git credentials. If the repo is ever made private, configure the remote `auth.access_token_path` with a sops-nix secret path; never commit a token.

The admin key can decrypt every secret and rekey recipients, so back it up offline. Guest host keys persist on VM disks; resetting a VM disk generates a new key, so add the new public key to `.sops.yaml`, run `sops updatekeys secrets/homelab.yaml`, and merge through a PR. Never bake private keys into images.

To edit secrets, run SOPS from the dev shell:

```sh
nix develop . --command just edit-secrets
```

## OpenWrt

`packages/linksys-mx2000.nix` builds an OpenWrt image for the Linksys MX2000 (`qualcommax/ipq50xx`, profile `linksys_mx2000`).

Known caveat: package evaluation fails on Linux due to IFD in `nix-openwrt-imagebuilder`. `just check`, `just ci`, and CI skip evaluating the OpenWrt package for now. `just build openwrt` remains available.

## Conventions

Commits must follow [Conventional Commits](https://www.conventionalcommits.org/), for example:

```text
feat: add openwrt package
fix: correct image profile
docs: describe bootstrap steps
```

Use ASCII punctuation in repo files. Keep shell out of Nix strings and Justfile recipes; prefer native Nix options and direct commands, with operator-only scripts in `scripts/`. Do not add runtime shell scripts to NixOS modules.

All changes go through a PR with required checks and squash merge. `main` is protected. CI checks commits and `just ci`; entering the dev shell installs the git hooks (`nixfmt`, `statix`, `deadnix`, and the commit-message check). Run `just commits` to check a range manually (defaults to `origin/main..HEAD`).
