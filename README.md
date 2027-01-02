# homelab

Nix flake for my bare-metal NixOS host, microVM-based k3s cluster, and OpenWrt firmware.

The previous `homelab-wsl` configuration is preserved on the `archive` branch.

**Documentation site:** <https://oojhome.github.io/docs/> owns architecture, WHY, runbooks, recovery, secrets, firmware, HA, networking, and storage guidance. Other repos: `k8s` (manifests), `containers` (images), `docs` (docs site), `iac` (GitHub config), `.github` (org profile).

## Requirements

- Linux/NixOS with Nix flakes and git. The dev shell and checks are Linux-only.
- GitHub access for clone/push (public repo read works over HTTPS).
- Admin SSH private key at `~/.ssh/id_ed25519`, matching `adminKey` in `flake.nix` and the `&admin` recipient in `.sops.yaml`. Keep an offline backup.

## Quick start

```sh
git clone https://github.com/oojhome/gitops.git ~/gitops
cd ~/gitops
nix develop
```

`nix develop` installs the git hooks (`nixfmt`, `statix`, `deadnix`, commit-message check) and provides `just`, `sops`, `kubectl`, `flux`, and the rest of the tooling.

### Fresh host install

No custom installer ISO or Ventoy setup: boot a generic NixOS minimal image, bring up networking, clone this repo, run disko, then `nixos-install --flake .#homelab`. Reboot and log in as `ooj` with the admin key; comin takes over. Adjust the WAN interface placeholder `eno1` in `hosts/homelab/default.nix` first if your NIC has a different name.

```sh
export NIX_CONFIG="experimental-features = nix-command flakes"
nix shell nixpkgs#git
git clone https://github.com/oojhome/gitops.git /tmp/gitops
cd /tmp/gitops
nix develop
sudo nix run github:nix-community/disko/latest -- --flake .#homelab --mode destroy,format,mount
sudo nixos-install --flake .#homelab
```

This is a fresh cluster, not a migration of `homelab-wsl` state. Fresh guest `/etc` volumes generate new SSH host keys, so rekey the existing `&kube-1/2/3` anchors in `.sops.yaml` and run `sops updatekeys --yes secrets/homelab.yaml` before the cluster can decrypt its token. Host comin stages updated guest runners; on a fresh cluster reboot the host or restart the guests one at a time so they boot the rekeyed closure, then use `just kubeconfig` and `just status`. Full sequence, including adding a node and recovery: <https://oojhome.github.io/docs/bootstrapping/> and <https://oojhome.github.io/docs/upgrading/>.

## Repo layout

- `.github/workflows/`: CI checks and firmware build/release workflow.
- `hosts/homelab/`: bare-metal host configuration and `disko.nix` (ext4 root + ESP, systemd-boot). The host is a hypervisor plus comin controller, with no k3s.
- `guests/`: k3s guest baseline (`kube.nix`), explicit node definitions (`kube-1.nix`, `kube-2.nix`, `kube-3.nix`), and declarative Flux bootstrap (`k3s-bootstrap.nix`).
- `modules/`: `comin.nix`, `nix-gc.nix` (weekly GC + store optimisation), `microvm-host.nix` (microVM runners, shared store, volumes, networking), `secrets.nix`.
- `network.nix`: shared cluster network constants (`gateway`, `prefixLength`, `dns`).
- `packages/`: Xiaomi AX3000T OpenWrt image definition.
- `scripts/`: operator scripts used by `just` and CI.
- `secrets/homelab.yaml`, `.sops.yaml`: encrypted guest secrets and recipients.
- `flake.nix`, `Justfile`: outputs, dev shell, checks, and common tasks.

Guests run as microvm.nix QEMU guests with the host `/nix/store` shared read-only via virtiofs, a tmpfs root, and persistent ext4 volumes for `/var` and `/etc` under `/var/lib/microvms/<name>/`. Host comin is the only reconciler; guests have no comin. Host switches stage new runners in `/var/lib/microvms/<name>/current` without restarting running guests.

## Commands

Run inside the dev shell (`nix develop`), typically on `homelab` itself for host-scoped commands:

| Command | Purpose |
|---|---|
| `just bootstrap` | Switch `homelab` (prompts) and wait for the configured guest count to be Ready plus Flux |
| `just switch` | Manually switch `homelab`; bootstrap/recovery only, verifies current hostname and prompts |
| `just kubeconfig` | Fetch `~/.kube/homelab.yaml` from the bootstrap guest (`kube-1`) and rewrite the API server to its IP |
| `just status` | Show nodes, Flux pods, and Flux kustomizations |
| `just rollout-microvms` | Restart `kube-2`, `kube-3`, `kube-1` one at a time with drain, Node Ready, and API readiness checks |
| `just edit-secrets` | Edit encrypted secrets with SOPS (uses `~/.ssh/id_ed25519`) |
| `just update` | Update `flake.lock` inputs other than the pinned `k8s` snapshot |
| `just update-k8s` | Refresh the pinned `k8s` manifests in `flake.lock` |
| `just build <target>` | Build a flake package (for example `just build openwrt-ax3000t`) |
| `just update-router` | Verify the image checksum and sysupgrade the router over SSH |
| `just clean` | Clean old Nix generations and garbage |
| `just commits` | Check commit messages follow Conventional Commits |

`just switch` refuses to run unless `hostnamectl --static` reports `homelab`. `just bootstrap` derives the expected Ready node count from `homelab.guests` and waits for Flux. `just kubeconfig` resolves the bootstrap guest (`services.k3s.clusterInit = true`) and its IP from the flake configuration.

## Conventions

Commits follow [Conventional Commits](https://www.conventionalcommits.org/), for example `feat: add openwrt package`, `fix: correct image profile`, `docs: describe bootstrap steps`. All changes go through a PR with green checks and squash merge; `main` is protected. Use ASCII punctuation in repo files. Never commit plaintext secrets; CI never decrypts secrets. Keep shell out of Nix strings and Justfile recipes, with operator-only scripts in `scripts/`.
