# Agent guidance

## Guardrails

- This repo is Linux/NixOS only. Do not add macOS targets or CI runners.
- Use Conventional Commits and open PRs with green checks. Squash merge to `main`; do not push directly to `main`.
- Normal deployments are pull-based via comin after merging to `main`. Do not manually switch, deploy, or restart the host or VMs except for bootstrap, recovery, or break-glass testing.
- There is no `deploy-rs` or Colmena. Manual recovery uses `just switch` for `homelab-wsl` or `nixos-rebuild switch --flake .#<host> --target-host root@<host>` for a guest.
- Never commit plaintext secrets. CI must never decrypt secrets. sops-nix applies only to the k3s guests; the host has no sops wiring.
- Keep shell out of Nix strings and Justfile recipes. Prefer native Nix options; NixOS modules must not run runtime shell scripts. Operator-only scripts live in `scripts/`.
- Do not add a self-hosted GitHub Actions runner; the repo is public.
- Risky changes go on a `testing-<hostname>` branch first so comin applies them with `test`; merge to `main` after verification.
- VM disks are copy-once under `/var/lib/vms/<name>/` and `restartIfChanged = false`. Deleting the state directory resets the VM from the current base image on next start and rotates its SSH host key; re-enroll the key in `.sops.yaml` and run `sops updatekeys secrets/homelab.yaml`.
- OpenWrt package evaluation fails on Linux due to IFD in `nix-openwrt-imagebuilder`; `just check` and CI intentionally skip it. Keep this caveat documented.
- README.md is the canonical current-state document. Keep AGENTS.md limited to guardrails and commands.

## Commands

```sh
nix develop              # installs git hooks; Linux only
just bootstrap           # guarded homelab-wsl switch + wait for 3 nodes and Flux
just kubeconfig          # fetch ~/.kube/homelab.yaml from kube-1
just status              # show nodes and Flux status
just check               # evaluate all NixOS configs and dev shell
just lint                # statix + deadnix + shellcheck scripts/*.sh
just format              # treefmt
just format-check        # check formatting without changes
just ci                  # check + lint + format-check
just switch              # manually switch homelab-wsl (prompts; bootstrap/recovery only)
just update              # update flake.lock inputs other than k8s
just update-k8s          # refresh the pinned k8s manifests in flake.lock
just build openwrt       # build OpenWrt image
just clean               # clean old Nix generations and garbage
just commits             # conventional commit check for origin/main..HEAD
just edit-secrets        # edit encrypted secrets with SOPS
```

## Current design

- Only `hosts/homelab-wsl/default.nix` remains as a host config; it hosts `homelab.guests = [ "kube-1" "kube-2" "kube-3" ]`.
- `modules/vm.nix` is the typed `homelab.vm` contract (IP, MAC, vCPU, memory, disk, CPU quota, MemoryHigh, and network defaults) and owns the qcow2/UEFI image and static network.
- `guests/kube.nix` is the k3s guest baseline; `guests/kube-1/2/3.nix` are explicit nodes. `kube-1` runs the declarative Flux bootstrap through k3s manifests and a sops template.
- `modules/vm-host.nix` is flat and uses `systemd.network.netdevs` for TAP devices, direct `ExecStartPre` disk seeding, `networking.hosts`, and `restartIfChanged = false`.
- `MemoryHigh = 2800M` is a soft throttle, not a hard cap. Each VM is limited to `CPUQuota = 150%` to leave headroom for the WSL host.
- `hosts/homelab/` and `hosts/base.nix` are gone; do not recreate them without an explicit design decision.
