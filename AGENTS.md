# Agent guidance

## Guardrails

- Documentation split: the docs site (https://oojhome.github.io/docs/) is canonical for architecture, WHY, runbooks, recovery, secrets, firmware, HA, networking, storage, and future plans. This repo's README.md is a quickstart and local command reference; keep it short and link to the docs site. Update both when behavior changes.
- This repo is Linux/NixOS only. Do not add macOS targets or CI runners.
- Use Conventional Commits and open PRs with green checks. Squash merge to `main`; do not push directly to `main`.
- One host: bare-metal NixOS `homelab` (`hosts/homelab/default.nix`, `hosts/homelab/disko.nix`) with disko ext4 root + ESP, systemd-boot, and WAN interface placeholder `eno1`. It is a pure hypervisor + comin controller with no k3s. Host modules are `modules/comin.nix`, `modules/nix-gc.nix`, and `modules/microvm-host.nix`. Install flow is a generic NixOS image, clone, disko, `nixos-install --flake .#homelab`; do not add Ventoy or custom installer ISO work, and there is no migration of `homelab-wsl` state.
- Normal deployments are pull-based via comin on `homelab` only. Guests have no comin; host comin is the sole reconciler. Do not manually switch, deploy, or restart the host or guests except for bootstrap, recovery, or break-glass testing.
- There is no `deploy-rs` or Colmena. Manual host recovery uses `just switch` for `homelab` (hostname-checked, prompts). Guests are headless microVMs with a read-only shared store and no guest comin; restart them from the host (`sudo systemctl restart microvm@<name>.service`) or recover/reset from the host. Broken guest networking or boot is recovered from the host.
- Guests are microvm.nix QEMU guests listed in `homelab.guests`: host `/nix/store` shared read-only via virtiofs, tmpfs guest root, and persistent ext4 volumes for `/var` (k3s/etcd state) and `/etc` (SSH host keys/machine-id) under `/var/lib/microvms/<name>/`. Host switches stage new runners in `/var/lib/microvms/<name>/current` without restarting running guests (`restartIfChanged = false`). Changing resources, MAC, or a guest closure needs a guest restart. Use `just rollout-microvms` (health-gated order kube-2, kube-3, kube-1 with drain/Node Ready/API checks), never restart all at once. Guests updated by rekey must boot the new runner to decrypt secrets because there is no guest comin.
- Keep shell out of Nix strings and Justfile recipes. Prefer native Nix options; NixOS modules must not run runtime shell scripts. Operator-only scripts live in `scripts/`.
- Do not add a self-hosted GitHub Actions runner; the repo is public.
- Do not add Cachix/Attic caches, a separate images repo, or GHCR for firmware. Firmware release assets are GitHub Releases with SHA256SUMS; public images must never contain secrets or WiFi PSKs. The Linksys MX2000 target is deprecated; the supported image is Xiaomi AX3000T (`mediatek/filogic`, `xiaomi_mi-router-ax3000t`). Initial stock flash is manual and variant-specific; `just update-router` verifies checksum and sysupgrades over SSH, and automatic router deployment is deferred.
- Risky changes go on a `testing-homelab` branch first so comin applies them with `test`; merge to `main` after verification. Host switches stage guest runners; running guests keep their current closure until rolled out.
- `network.nix` is the single source for shared gateway, prefixLength, and DNS. Per-guest `homelab.vm` holds only IP, MAC, and resources; do not reintroduce per-guest network options. Guest static networking is matched by MAC via systemd-networkd on isolated `virbr0` with host NAT; do not add tap netdevs. Firewall is enabled on host and guests. Guest kernel must keep TUN for future NetBird; the overlay must not hijack `10.0.0.0/24` or k3s subnets.
- Every kube guest is a k3s server with embedded etcd; there is no agent/worker role. Keep the server count odd. Control-plane HA is etcd only on one physical host: host reboot/kernel/power/disk is a SPOF, and true HA needs three physical failure domains. kubeconfig points at kube-1 until a stable VIP exists; workloads need replicas, topology spread, and PDBs, and local-path storage is not HA.
- Joiner resets (`kube-2`/`kube-3`) are one at a time: verify the guest unit is inactive, remove its stale embedded-etcd member on a surviving server, `kubectl delete node <name>`, remove `/var/lib/microvms/<name>/` (both `/var` and `/etc` volumes), re-stage the runner, start the guest, clear stale known-hosts entries, enroll the new SSH host key, and rekey; because guests have no comin, restart the guest after the rekey merge so it boots the updated runner. Never reset `kube-1` standalone (`clusterInit`, no `serverAddr`); no tested snapshot restore runbook exists, so follow official k3s docs, or rebuild all three with kube-1 first. Do not delete or reseed volumes after rekeying. Local snapshots are not an off-host backup; none is configured. `k3s_cluster_token` rotation has no tested runbook. Removing a node: stop/verify the guest inactive, remove its etcd member, delete its Kubernetes Node, remove config/anchor/reference and rekey, then remove `/var/lib/microvms/<name>/` after the host switch.
- Never commit plaintext secrets. CI must never decrypt secrets. sops-nix applies only to the k3s guests; the host has no sops wiring and is not a recipient. If the repo becomes private, host comin token auth requires re-adding sops-nix, `modules/secrets.nix`, and a host recipient in `.sops.yaml`.
- Guest host keys live in the persistent `/etc` volume and belong in the existing `.sops.yaml` anchors under `keys` with matching `creation_rules.key_groups.age` references. Replacing/resetting a guest replaces its existing anchor value and keeps its `key_groups` reference; only removing a node deletes the anchor and reference. Do not append duplicate anchors. All listed guests share `k3s_cluster_token` and `flux_sops_age_key` (broad trust, not least privilege), k3s secrets-at-rest encryption is not configured, and admin-key rotation has no tested runbook.
- `just bootstrap` waits for exactly the `homelab.guests` count of Ready nodes plus Flux and times out if run before fresh-cluster SSH host keys are enrolled and the rekeyed closure is running.
- Weekly host Nix GC runs with `--delete-older-than 14d` and `auto-optimise-store = true`; guests share the host store read-only, so host GC removes old guest closures too.
- `just update-k8s` updates the pinned k8s manifests; merging lets host comin stage the updated `kube-1` runner.
- OpenWrt package evaluation fails on Linux due to IFD in `nix-openwrt-imagebuilder`; `just check` and CI intentionally skip it. Keep this caveat documented; the firmware workflow builds the image directly.
- Keep `AGENTS.md` limited to guardrails and commands.

## Commands

```sh
nix develop              # installs git hooks; Linux only
just bootstrap           # guarded homelab switch + wait for configured guest count and Flux
just switch              # manually switch homelab (hostname-checked; prompts)
just rollout-microvms    # health-gated restart of kube-2, kube-3, kube-1
just kubeconfig          # fetch ~/.kube/homelab.yaml from the configured bootstrap guest
just status              # show nodes and Flux status
just check               # evaluate all NixOS configs and dev shell (skips OpenWrt)
just lint                # statix + deadnix + shellcheck scripts/*.sh
just format              # treefmt
just format-check        # check formatting without changes
just ci                  # check + lint + format-check
just update              # update flake.lock inputs other than k8s
just update-k8s          # refresh the pinned k8s manifests in flake.lock
just build openwrt-ax3000t # build the OpenWrt image
just update-router       # verify checksum and sysupgrade the router over SSH
just clean               # clean old Nix generations and garbage
just commits             # conventional commit check for origin/main..HEAD
just edit-secrets        # edit encrypted secrets with SOPS
```
