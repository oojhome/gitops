# homelab

Nix flake for my homelab infrastructure and OpenWrt images.

The previous homelab configuration is preserved on the `archive` branch.

## Layout

- `.github/workflows/` — CI checks
- `hosts/homelab/` — NixOS configuration for the future bare-metal homelab host
- `hosts/homelab-wsl/` — NixOS-WSL configuration; currently hosts the `kube-1/2/3` microVMs
- `guests/` — guest topology and modules: `inventory.nix`, `base.nix`, `microvm.nix`, `k3s.nix`, `k3s-bootstrap.nix`, `fullvm.nix`
- `modules/` — shared NixOS modules (`secrets.nix`, `microvm-host.nix`, `fullvm-host.nix`)
- `img/linksys-mx2000/` — OpenWrt image definition for the Linksys MX2000
- `flake.nix` — NixOS hosts, packages, dev shell, checks, formatter
- `Justfile` — common tasks

## Commands

Run inside the dev shell (`nix develop`):

| Command | Purpose |
|---|---|
| `just` | List recipes |
| `just bootstrap` | Switch `homelab-wsl` and wait for nodes, Flux, and `hello` |
| `just kubeconfig` | Fetch `~/.kube/homelab.yaml` from the bootstrap node |
| `just status` | Show nodes, Flux, and `hello` status |
| `just format` | Format all Nix files |
| `just lint` | Run `statix` and `deadnix` |
| `just check` | Evaluate all NixOS configurations and dev shell |
| `just test` | Run `check` + `lint` |
| `just commits` | Check commit messages follow Conventional Commits |
| `just edit-secrets` | Edit encrypted host secrets with SOPS (uses `~/.ssh/id_ed25519`) |
| `just switch <host>` | Manually switch the current machine to a host (`homelab` or `homelab-wsl`); bootstrap/recovery only, prompts for confirmation |
| `just update` | Update `flake.lock` inputs other than the pinned `k8s` bootstrap snapshot |
| `just update-k8s` | Refresh the pinned `k8s` Flux bootstrap manifests in `flake.lock` |
| `just deploy <target>` | Deploy a full VM with `deploy-rs` (e.g. `just deploy ops`) |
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

4. If this is a new host identity, enroll its SSH host public key in SOPS before switching:

   ```sh
   cat /etc/ssh/ssh_host_ed25519_key.pub
   # add that ssh-ed25519 line to .sops.yaml, then:
   sops updatekeys secrets/homelab.yaml
   ```

   Commit the updated `.sops.yaml` and `secrets/homelab.yaml` through the normal PR flow. Your admin key (`~/.ssh/id_ed25519`) must be available to run `sops updatekeys`.

5. Bootstrap or switch the host:

   ```sh
   # On the current NixOS-WSL host (also waits for nodes, Flux, and hello):
   just bootstrap
   # On bare metal later:
   just switch homelab
   ```

6. Refresh kubeconfig and inspect the cluster:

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

The current `homelab-wsl` host runs the three k3s microVMs. NixOS changes are applied manually with `just switch homelab-wsl` (warning + confirmation; bootstrap/recovery only). `just bootstrap` wraps that switch and waits for the cluster to come up. Changed microVMs are restarted automatically by the host switch (`restartIfChanged = true`), then k3s, Flux bootstrap, and apps come back on their own.

It also runs a full QEMU VM named `ops` at `10.0.0.21` with its own writable disk and Nix store. The host owns its disk, network, and base image; `ops` itself is updated separately with `deploy-rs`:

```sh
just deploy ops
```

`fullvm-ops.service` has `restartIfChanged = false`, so host switches rebuild the base image for a future reset but leave the running VM alone. Deleting `/var/lib/vms/ops/` resets it from the current base image on next start.

Kubernetes apps are GitOps: images are built by `oojhome/containers` and pushed to GHCR, manifests live in `oojhome/k8s`, and Flux reconciles `clusters/homelab/apps` on `main`. Flux bootstrap is automatic: `kube-1` applies the Flux manifests pinned by the `k8s` flake input on every boot, waits for the Flux CRDs, and then applies the sync objects. Flux does not manage `flux-system`, so there is only one owner. To upgrade Flux, update `gotk-components.yaml` in `k8s`, merge it, run `just update-k8s`, and switch the host. See `oojhome/k8s/README.md`.

Planned for bare metal: a host-side pull-based update loop (NixOS `system.autoUpgrade` or a systemd timer) that resolves `main` to a commit SHA, rebuilds and switches, logs the deployed SHA, and does not reboot automatically. MicroVM guests will be updated with `deploy-rs` from the hypervisor/ops controller. `just switch <host>` remains the manual bootstrap/recovery path.

## Secrets

Host secrets are managed with `sops-nix` and encrypted in `secrets/homelab.yaml` using SOPS's native SSH-key age support. `.sops.yaml` lists raw SSH public-key recipients:

- the homelab host SSH Ed25519 key (`/etc/ssh/ssh_host_ed25519_key.pub`) for decryption on the host;
- the admin user's SSH Ed25519 key (`~/.ssh/id_ed25519.pub`) for editing secrets locally.

`modules/secrets.nix` derives the host key path from `config.services.openssh.hostKeys` and passes it to `sops.age.sshKeyFile`; there is no key conversion and no `/var/lib/sops-nix` key. The admin key can decrypt every secret and rekey recipients, so back it up offline. Host keys are bootstrap identities for SSH and `deploy-rs` trust and should be backed up separately; a fresh host can rotate by adding its new public key to `.sops.yaml` and running `sops updatekeys secrets/homelab.yaml`. Never bake private keys into images.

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

CI checks the commits in each pull request and `main` push. Entering the dev shell installs the git hooks via Nix (`nixfmt`, `statix`, `deadnix`, and the commit-message check). Run `just commits` to check a range manually (defaults to `origin/main..HEAD`).
