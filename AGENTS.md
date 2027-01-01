# Agent guidance

## Guardrails

- This repo is Linux/NixOS only. Do not add macOS targets or CI runners.
- Use Conventional Commits and open PRs with green checks. Squash merge to `main`; do not push directly to `main`.
- Normal deployments are pull-based via comin after merging to `main`. Do not manually switch, deploy, or restart the host or VMs except for bootstrap, recovery, or break-glass testing.
- There is no `deploy-rs` or Colmena. Manual recovery uses `just switch` for `homelab-wsl` (verifies current hostname and prompts) or `nixos-rebuild switch --flake .#<host> --target-host root@<host>` from the repo root on a NixOS host where guest names resolve. VMs are `-nographic` with no interactive console or boot menu, so broken guest networking or boot requires host-level recovery/reset.
- Never commit plaintext secrets. CI must never decrypt secrets. sops-nix applies only to the k3s guests; the host has no sops wiring. If the repo becomes private, host comin token auth requires re-adding sops-nix, `modules/secrets.nix`, and a host recipient in `.sops.yaml`.
- Keep shell out of Nix strings and Justfile recipes. Prefer native Nix options; NixOS modules must not run runtime shell scripts. Operator-only scripts live in `scripts/`.
- Do not add a self-hosted GitHub Actions runner; the repo is public.
- Risky changes go on a `testing-<hostname>` branch first so comin applies them with `test`; merge to `main` after verification.
- `network.nix` is the single source for shared gateway, prefixLength, and DNS. Per-guest `homelab.vm` holds only IP, MAC, and resources; do not reintroduce per-guest network options.
- `restartIfChanged = false` means changing `vcpu`, `mem`, `cpuQuota`, `memoryHigh`, or `mac` has no effect until the matching `vm-kube-N.service` is restarted manually on the host, one at a time. `diskSize` only affects new base images; existing qcow2 disks are never resized.
- VM disks are copy-once under `/var/lib/vms/<name>/`. Joiner resets (`kube-2`/`kube-3`) are one at a time: verify the VM is stopped, `kubectl delete node <name>`, verify/remove the stale embedded-etcd member on a surviving server, remove state, re-enroll the new SSH key, and rekey; also clear stale known-hosts entries. Never reset `kube-1` standalone (`clusterInit`, no `serverAddr`); no tested snapshot restore runbook exists, so follow official k3s docs, or rebuild all three nodes together with `kube-1` first. Local snapshots are not an off-host backup; none is configured. `k3s_cluster_token` rotation has no tested runbook. Partial first-time copies are not overwritten by `cp --no-clobber`. Remove stale `/var/lib/vms/<name>/` state after removing a node from config.
- Host SSH uses the admin key with password authentication and root password login disabled; there is no default host password. `switch-host.sh` refuses to run unless the current static hostname is `homelab-wsl`.
- Guest host keys belong in the existing `.sops.yaml` anchors under `keys` with matching `creation_rules.key_groups.age` references; replace values on re-enrollment instead of appending duplicate anchors, and remove old anchors on reset/removal. All listed guests share `k3s_cluster_token` and `flux_sops_age_key` (broad trust, not least privilege), and k3s secrets-at-rest encryption is not configured.
- `just bootstrap` waits for exactly the `homelab.guests` count of Ready nodes plus Flux and times out if run before fresh-cluster SSH host keys are enrolled and comin applies the updated secret.
- `just update-k8s` updates the pinned k8s manifests; merging lets comin on `kube-1` apply them without a host switch.
- OpenWrt package evaluation fails on Linux due to IFD in `nix-openwrt-imagebuilder`; `just check` and CI intentionally skip it. Keep this caveat documented.
- README.md is the canonical current-state document. Keep AGENTS.md limited to guardrails and commands.

## Commands

```sh
nix develop              # installs git hooks; Linux only
just bootstrap           # guarded homelab-wsl switch + wait for configured guest count and Flux
just kubeconfig          # fetch ~/.kube/homelab.yaml from the configured bootstrap guest
just status              # show nodes and Flux status
just check               # evaluate all NixOS configs and dev shell
just lint                # statix + deadnix + shellcheck scripts/*.sh
just format              # treefmt
just format-check        # check formatting without changes
just ci                  # check + lint + format-check
just switch              # manually switch homelab-wsl (hostname-checked; prompts)
just update              # update flake.lock inputs other than k8s
just update-k8s          # refresh the pinned k8s manifests in flake.lock
just build openwrt       # build OpenWrt image
just clean               # clean old Nix generations and garbage
just commits             # conventional commit check for origin/main..HEAD
just edit-secrets        # edit encrypted secrets with SOPS
```
