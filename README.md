# homelab

Nix flake for my homelab infrastructure and OpenWrt images.

The previous homelab configuration is preserved on the `archive` branch.

## Layout

- `.github/workflows/` — CI checks
- `hosts/homelab/` — NixOS configuration for the future bare-metal homelab host
- `hosts/homelab-wsl/` — NixOS-WSL configuration; currently hosts the `kube-1/2/3` QEMU VMs
- `guests/` — VM topology and modules: `inventory.nix`, `base.nix`, `vm.nix`, `k3s.nix`, `k3s-bootstrap.nix`
- `modules/` — shared NixOS modules (`comin.nix`, `secrets.nix`, `vm-host.nix` and its local helper scripts)
- `scripts/` — top-level/shared operational scripts used by `just` and CI
- `img/linksys-mx2000/` — OpenWrt image definition for the Linksys MX2000
- `flake.nix` — NixOS hosts, packages, dev shell, checks, formatter
- `Justfile` — common tasks

## Commands

Run inside the dev shell (`nix develop`):

| Command | Purpose |
|---|---|
| `just` | List recipes |
| `just bootstrap` | Switch `homelab-wsl` and wait for nodes, Flux, and `hello` (existing cluster) |
| `just kubeconfig` | Fetch `~/.kube/homelab.yaml` from the bootstrap node |
| `just status` | Show nodes, Flux, and `hello` status |
| `just format` | Format all Nix files |
| `just lint` | Run `statix`, `deadnix`, and `shellcheck` |
| `just check` | Evaluate all NixOS configurations and dev shell |
| `just test` | Run `check` + `lint` |
| `just commits` | Check commit messages follow Conventional Commits |
| `just edit-secrets` | Edit encrypted host secrets with SOPS (uses `~/.ssh/id_ed25519`) |
| `just switch <host>` | Manually switch the current machine to a host (`homelab` or `homelab-wsl`); bootstrap/recovery only, prompts for confirmation |
| `just update` | Update `flake.lock` inputs other than the pinned `k8s` bootstrap snapshot |
| `just update-k8s` | Refresh the pinned `k8s` Flux bootstrap manifests in `flake.lock` |
| `just deploy <target>` | Manual break-glass VM deploy with `deploy-rs` (e.g. `just deploy kube-1`) |
| `just build <target>` | Build a flake package (e.g. `just build openwrt`) |
| `just clean` | Clean old Nix generations and garbage |

## Fresh machine

### Fresh NixOS / Linux box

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
   just switch homelab-wsl
   ```

   On a fresh cluster, the new k3s VMs generate their own SSH host keys, so they cannot decrypt the k3s token until those keys are enrolled in SOPS.

5. Enroll the k3s VM host keys:

   ```sh
   for h in kube-1 kube-2 kube-3; do
     ssh -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no root@$h \
       cat /etc/ssh/ssh_host_ed25519_key.pub
   done
   ```

   Add those `ssh-ed25519` lines to `.sops.yaml`, then rule them into the secret and deploy the updated closures:

   ```sh
   sops updatekeys secrets/homelab.yaml
   just deploy kube-1
   just deploy kube-2
   just deploy kube-3
   ```

   Commit the updated `.sops.yaml` and `secrets/homelab.yaml` through the normal PR flow.

6. After the cluster is up, refresh kubeconfig and inspect:

   ```sh
   just kubeconfig
   export KUBECONFIG="$HOME/.kube/homelab.yaml"
   just status
   ```

7. Build the OpenWrt image:

   ```sh
   just build openwrt
   ```

## Deployment

There is no self-hosted GitHub Actions runner. All workflows use GitHub-hosted runners; a self-hosted runner on this public repository would expose the homelab host to untrusted workflow code.

The current `homelab-wsl` host runs three QEMU VMs: `kube-1/2/3` for k3s. Each VM has its own writable disk and Nix store.

Normal NixOS updates are pull-based via comin on the host and all kube VMs:

- comin polls `https://github.com/oojhome/gitops.git` `main` every 60s and applies the matching `nixosConfigurations.<hostname>`.
- Push risky changes to a `testing-<hostname>` branch (e.g. `testing-kube-1`); comin applies it with `switch-to-configuration test`, leaving the bootloader untouched so a reboot returns to the previous generation.
- Merge to `main` for normal rollout. Merging does not immediately deploy; each node picks up the commit on its next poll.
- `main` uses `switch`. Kernel/bootloader changes are staged and need a controlled reboot; comin does not reboot automatically.

Comin has no automatic post-deploy rollback yet. If a `main` deployment leaves a node unhealthy, recover via a new fix commit, console/boot menu, or manual generation switch. `deploy-rs` remains the manual break-glass path and provides magic rollback:

```sh
just deploy kube-1
just deploy kube-2
just deploy kube-3
```

The host owns VM disks, networking, and base images, but does not restart running VMs on host switch (`restartIfChanged = false`). Host bootstrap/recovery still uses the guarded manual switch:

```sh
just switch homelab-wsl
```

Existing VMs need a one-time manual `just deploy kube-*` to install comin on their disks; fresh VMs built from the updated base image already include it. Deleting a VM's state directory under `/var/lib/vms/<name>/` resets it from the current base image on the next start; its generated SSH host key changes, so re-enroll it in `.sops.yaml` if it is a k3s node.

Kubernetes apps are GitOps: images are built by `oojhome/containers` and pushed to GHCR, manifests live in `oojhome/k8s`, and Flux reconciles `clusters/homelab/apps` on `main`. Flux bootstrap is automatic: `kube-1` applies the Flux manifests pinned by the `k8s` flake input on every boot, waits for the Flux CRDs, and then applies the sync objects. Flux does not manage `flux-system`, so there is only one owner. To upgrade Flux, update `gotk-components.yaml` in `k8s`, merge it, run `just update-k8s`, and switch the host. See `oojhome/k8s/README.md`.

The same comin module is imported by `hosts/homelab`, so bare metal will get pull-based updates once the host hardware/disko config exists. `just switch <host>` remains the manual bootstrap/recovery path.

## Secrets

Host and guest secrets are managed with `sops-nix` and encrypted in `secrets/homelab.yaml` using SOPS's native SSH-key age support. `.sops.yaml` lists raw SSH public-key recipients:

- the `homelab` host SSH Ed25519 key (`/etc/ssh/ssh_host_ed25519_key.pub`);
- the admin user's SSH Ed25519 key (`~/.ssh/id_ed25519.pub`) for editing secrets locally;
- the `kube-1/2/3` guest SSH Ed25519 keys for decrypting the k3s token inside each VM.

`modules/secrets.nix` derives the ed25519 host key path from `config.services.openssh.hostKeys` and passes it to `sops.age.sshKeyFile`; there is no key conversion and no `/var/lib/sops-nix` age key. Each k3s VM decrypts `k3s_cluster_token` itself with its own `/etc/ssh/ssh_host_ed25519_key`.

comin reads the public `gitops` repo over HTTPS and needs no Git credentials. If the repo is ever made private, configure the remote `auth.access_token_path` with a `sops-nix` secret path; never commit a token.

`secrets/homelab.yaml` also holds `flux_sops_age_key`, the cluster age key used by Flux to decrypt SOPS-encrypted Kubernetes secrets. `kube-1`'s bootstrap service writes it to the `flux-system/sops-age` Secret; the matching public recipient is in the `k8s` repo's `.sops.yaml`.

The admin key can decrypt every secret and rekey recipients, so back it up offline. Guest host keys persist on their VM disks; resetting a VM disk generates a new key, so add the new public key to `.sops.yaml` and run `sops updatekeys secrets/homelab.yaml`, then deploy the VM. Never bake private keys into images.

To edit secrets, run SOPS from the dev shell; it uses `~/.ssh/id_ed25519` automatically:

```sh
nix develop . --command just edit-secrets
```

## Conventions

Commits must follow [Conventional Commits](https://www.conventionalcommits.org/), for example:

```text
feat: add openwrt package
fix: correct image profile
docs: describe bootstrap steps
```

CI checks the commits in each pull request and `main` push. Entering the dev shell installs the git hooks via Nix (`nixfmt`, `statix`, `deadnix`, and the commit-message check); `just lint` also runs `shellcheck` on top-level scripts. Run `just commits` to check a range manually (defaults to `origin/main..HEAD`).
