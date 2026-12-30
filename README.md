# homelab

Nix flake for my homelab infrastructure and OpenWrt images.

The previous homelab configuration is preserved on the `archive` branch.

## Layout

- `.github/workflows/` — CI checks
- `hosts/homelab/` — NixOS configuration for the future bare-metal homelab host
- `hosts/homelab-wsl/` — NixOS-WSL configuration; currently hosts the `kube-1/2/3` microVMs
- `guests/` — microVM guest definitions (`kube-1`, `kube-2`, `kube-3`)
- `modules/` — shared NixOS modules (`secrets.nix`, `microvm-host.nix`)
- `img/linksys-mx2000/` — OpenWrt image definition for the Linksys MX2000
- `flake.nix` — NixOS hosts, packages, dev shell, checks, formatter
- `Justfile` — common tasks

## Commands

Run inside the dev shell (`nix develop`):

| Command | Purpose |
|---|---|
| `just` | List recipes |
| `just format` | Format all Nix files |
| `just lint` | Run `statix` and `deadnix` |
| `just check` | Validate flake syntax/inputs/outputs |
| `just test` | Run `check` + `lint` |
| `just commits` | Check commit messages follow Conventional Commits |
| `just switch <host>` | Manually switch the current machine to a host (`homelab` or `homelab-wsl`); bootstrap/recovery only, prompts for confirmation |
| `just update` | Update `flake.lock` |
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

4. Switch the host (on first run, `just switch` copies `/etc/nixos/hardware-configuration.nix` into the host directory):

   ```sh
   # On the current NixOS-WSL host:
   just switch homelab-wsl
   # On bare metal later:
   just switch homelab
   ```

5. Build the OpenWrt image:

   ```sh
   just build openwrt
   ```

## Deployment

There is no self-hosted GitHub Actions runner. All workflows use GitHub-hosted runners; a self-hosted runner on this public repository would expose the homelab host to untrusted workflow code.

The current `homelab-wsl` host runs the three k3s microVMs. NixOS changes are applied manually with `just switch homelab-wsl` (warning + confirmation; bootstrap/recovery only). Kubernetes apps are GitOps: images are built by `oojhome/containers` and pushed to GHCR, manifests live in `oojhome/k8s`, and Flux reconciles `main`; see `oojhome/k8s/README.md` for the one-time Flux bootstrap.

Planned for bare metal: a host-side pull-based update loop (NixOS `system.autoUpgrade` or a systemd timer) that resolves `main` to a commit SHA, rebuilds and switches, logs the deployed SHA, and does not reboot automatically. MicroVM guests will be updated with `deploy-rs` from the hypervisor/ops controller. `just switch <host>` remains the manual bootstrap/recovery path.

## Secrets

Host secrets are managed with `sops-nix` and encrypted in `secrets/homelab.yaml` using SOPS/age. `.sops.yaml` lists two age recipients:

- the homelab host SSH Ed25519 key (`ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub`) for decryption on the host;
- the admin user's SSH Ed25519 key (`ssh-to-age < ~/.ssh/id_ed25519.pub`) for editing secrets locally.

The host decrypts via `/etc/ssh/ssh_host_ed25519_key` (`sops.age.sshKeyPaths` in `modules/secrets.nix`); there is no separate `/var/lib/sops-nix` key. The host SSH key is therefore a bootstrap identity: back it up/provision it separately and never bake it into images.

To edit secrets, convert your local SSH key to an age key once, then use `sops` from the dev shell:

```sh
mkdir -p ~/.config/sops/age
nix develop . --command bash -c 'ssh-to-age -private-key -i ~/.ssh/id_ed25519 > ~/.config/sops/age/keys.txt'
nix develop . --command sops secrets/homelab.yaml
```

## Conventions

Commits must follow [Conventional Commits](https://www.conventionalcommits.org/), for example:

```text
feat: add openwrt package
fix: correct image profile
docs: describe bootstrap steps
```

CI checks the commits in each pull request and `main` push. Entering the dev shell installs the git hooks via Nix (`nixfmt`, `statix`, `deadnix`, and the commit-message check). Run `just commits` to check a range manually (defaults to `origin/main..HEAD`).
