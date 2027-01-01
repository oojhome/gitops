# homelab

Nix flake for my homelab infrastructure and OpenWrt images.

The previous homelab configuration is preserved on the `archive` branch.

## Layout

- `.github/workflows/`: CI checks
- `network.nix`: shared cluster network constants (`gateway`, `prefixLength`, `dns`) imported by both guest and host modules
- `hosts/homelab-wsl/default.nix`: the only NixOS host configuration; the flake imports the home-manager and NixOS-WSL modules, and the host module imports the dotfiles common module, comin, and the VM host module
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

Shared cluster network settings live in `network.nix` and are imported by both `modules/vm.nix` and `modules/vm-host.nix`. Changing `gateway` or `prefixLength` updates both the host bridge and every guest together; changing `dns` updates guest resolvers only. Per-guest network options are limited to IP and MAC.

Each guest declares its own `homelab.vm` resources explicitly:

- `kube-1`: `10.0.0.11`, MAC `02:00:00:00:00:11`, 2 vCPU, 2560 MiB RAM, 8192 MiB disk, `cpuQuota = 150`, `memoryHigh = 2800`, `clusterInit = true`, Flux bootstrap
- `kube-2`: `10.0.0.12`, MAC `02:00:00:00:00:12`, 2 vCPU, 2560 MiB RAM, 8192 MiB disk, `cpuQuota = 150`, `memoryHigh = 2800`, joins `https://10.0.0.11:6443`
- `kube-3`: `10.0.0.13`, MAC `02:00:00:00:00:13`, 2 vCPU, 2560 MiB RAM, 8192 MiB disk, `cpuQuota = 150`, `memoryHigh = 2800`, joins `https://10.0.0.11:6443`

`homelab.guests` on the host is the explicit list of guest configurations hosted there. The host reads each guest's `config.homelab.vm` from `self.nixosConfigurations.<name>`.

## Commands

Run inside the dev shell (`nix develop`):

| Command | Purpose |
|---|---|
| `just` | List recipes |
| `just bootstrap` | Switch `homelab-wsl` (prompts) and wait for the configured guest count to be Ready plus Flux |
| `just kubeconfig` | Fetch `~/.kube/homelab.yaml` from the configured bootstrap guest and rewrite the API server to its configured IP |
| `just status` | Show nodes, Flux pods, and Flux kustomizations |
| `just format` | Format all Nix files |
| `just format-check` | Check formatting without modifying files |
| `just lint` | Run `statix`, `deadnix`, and `shellcheck scripts/*.sh` |
| `just check` | Evaluate all NixOS configurations and the dev shell (skips the OpenWrt package IFD path) |
| `just ci` | Run `check`, `lint`, and `format-check` |
| `just commits` | Check commit messages follow Conventional Commits |
| `just edit-secrets` | Edit encrypted secrets with SOPS (uses `~/.ssh/id_ed25519`) |
| `just switch` | Manually switch `homelab-wsl`; bootstrap/recovery only, verifies current hostname and prompts |
| `just update` | Update `flake.lock` inputs other than the pinned `k8s` snapshot |
| `just update-k8s` | Refresh the pinned `k8s` manifests in `flake.lock` |
| `just build <target>` | Build a flake package (e.g. `just build openwrt`) |
| `just clean` | Clean old Nix generations and garbage |

`just switch` refuses to run unless `hostnamectl --static` reports `homelab-wsl`. It always prompts and is only a bootstrap/recovery path. `scripts/kubeconfig.sh` resolves the bootstrap guest (the `homelab.guests` entry with `services.k3s.clusterInit = true`) and its IP from the flake configuration using `nix eval`, so both the SSH target (`root@<guest>`) and API server address follow the config. `scripts/bootstrap.sh` derives the expected Ready node count from the same `homelab.guests` list (currently 3 servers).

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

4. Before the first switch, prepare host identity and access:

   - The host's static hostname must already be `homelab-wsl`, because `just switch` refuses any other hostname. On a fresh NixOS-WSL box, set it with `sudo hostnamectl set-hostname homelab-wsl` (or ensure the existing NixOS-WSL host configuration sets `networking.hostName = "homelab-wsl"`).
   - Restore the existing admin private key to `~/.ssh/id_ed25519` (mode `600`) from offline backup before guest key collection, SOPS rekeying, or bootstrap. It must match `adminKey` in `flake.nix` and the `&admin` recipient in `.sops.yaml`.

5. Start the host and its VMs:

   ```sh
   just switch
   ```

   `just switch` prompts for confirmation. The host has no default password (`initialPassword` is not set); log in as `ooj` with the admin SSH key from `flake.nix`, or use the WSL default user from Windows. OpenSSH sets `PermitRootLogin = "prohibit-password"` and `PasswordAuthentication = false`; user `ooj` gets `adminKey` as an authorized key, and `security.sudo.wheelNeedsPassword = false` makes passwordless wheel sudo explicit so admin-key-only access does not lock out administration.

6. On a fresh cluster, the new k3s VMs generate their own SSH host keys, so they cannot decrypt the k3s token until those keys are enrolled in SOPS:

   ```sh
   for h in kube-1 kube-2 kube-3; do
     ssh -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no root@$h \
       cat /etc/ssh/ssh_host_ed25519_key.pub
   done
   ```

   Existing `.sops.yaml` already has `&kube-1`, `&kube-2`, and `&kube-3` anchors under `keys` and matching `*kube-N` references under `creation_rules.key_groups.age`. Replacing or resetting a guest means replacing the value of its existing anchor and keeping its `key_groups` reference; removing a node means deleting both its anchor and its `key_groups` reference. Do not append duplicate anchors or duplicate references. Only then update the encrypted secret:

   ```sh
   sops updatekeys --yes secrets/homelab.yaml
   ```

   Commit the updated `.sops.yaml` and `secrets/homelab.yaml` through the normal PR flow. comin on each guest picks up the new closure; no deploy step is required.

7. Fresh-cluster order matters: `just bootstrap` waits for exactly the `homelab.guests` count of Ready nodes and Flux, so it times out if run before the guest host keys are enrolled and comin has applied the updated secret. Start with `just switch`, enroll the keys, merge that PR, wait for comin/cluster formation, then use `just kubeconfig`, `just status`, or `just bootstrap` on the already-keyed cluster.

8. Refresh kubeconfig and inspect:

   ```sh
   just kubeconfig
   export KUBECONFIG="$HOME/.kube/homelab.yaml"
   just status
   ```

`scripts/kubeconfig.sh` disables SSH known-host checking because guest host keys live on their writable VM disks and change if a disk is reset. SSH runs over the local host-only bridge network, so the local host is the trust boundary. Restore host-key verification if the network topology changes.

## Deployment

There is no self-hosted GitHub Actions runner. All workflows use GitHub-hosted runners; a self-hosted runner on this public repository would expose the homelab host to untrusted workflow code.

Normal NixOS updates are pull-based via comin on `homelab-wsl` and all kube guests:

- comin polls `https://github.com/oojhome/gitops.git` `main` every 60s and applies the matching `nixosConfigurations.<hostname>`.
- Push risky changes to a `testing-<hostname>` branch (e.g. `testing-kube-1`); comin applies it with `switch-to-configuration test`, leaving the bootloader untouched so a reboot returns to the previous generation.
- Merge to `main` for normal rollout. `main` uses `switch`.
- Kernel/bootloader changes are staged and need a controlled reboot; comin does not reboot automatically.
- comin's hostname is coupled to the flake attribute: by default it looks up `nixosConfigurations.<config.networking.hostName>`. Keep the flake attr, `networking.hostName`, and any explicit `services.comin.hostname` aligned; `homelab-wsl` is named to match its flake attr.

Comin has no automatic post-deploy rollback. There is no `deploy-rs` or Colmena. If `main` leaves a node unhealthy, recover with a fix commit or manual recovery.

### Recovery

Run manual guest recovery from the repo root on the host where guest names resolve (the host's `networking.hosts` maps `kube-1/2/3`). `nixos-rebuild` is available on NixOS, not from the dev shell itself:

```sh
nixos-rebuild switch --flake .#kube-1 --target-host root@kube-1
```

This requires `root@kube-1` to be reachable over the local bridge. The VMs run `-nographic`, so there is no interactive VM console or boot menu. If guest networking is broken or a guest cannot boot, remote `nixos-rebuild` and guest-side boot-menu rollback are unavailable; use host-level recovery. For a joiner (`kube-2` or `kube-3`), that can include the joiner reset procedure below. Do not reset `kube-1` standalone; it requires the official snapshot-restore procedure or the full three-node rebuild below. Host recovery uses `just switch` (only `homelab-wsl`, prompts); other hostnames are refused.

### VM host behavior

- Each VM runs from its own writable disk and Nix store under `/var/lib/vms/<name>/`.
- VM disks are copy-once. On first start, the host copies the guest qcow2 image into `/var/lib/vms/<name>/disk.qcow2` with `cp --no-clobber --reflink=auto --sparse=always` and seeds `efi-vars.fd` with plain `cp --no-clobber` (no reflink or sparse flags). Later host switches build a new base image but do not replace existing VM disks.
- Copy-once has a partial-copy risk: `cp --no-clobber` leaves any existing destination untouched. If the host was interrupted during first seeding, inspect or remove incomplete `disk.qcow2`/`efi-vars.fd` while the VM service is stopped before starting it again.
- `vm-*` services set `restartIfChanged = false`, so host switches update unit definitions but do not restart running VMs. Changing `vcpu`, `mem`, `cpuQuota`, `memoryHigh`, or `mac` in a guest's `homelab.vm` has no effect until the corresponding host unit is restarted manually, one VM at a time on the host:

  ```sh
  sudo systemctl restart vm-kube-1.service
  # wait for the node to become Ready, then repeat for kube-2 and kube-3
  ```

  Verify the new unit definition is active after host comin has applied the merge. Restarting a VM reboots the guest and briefly removes one etcd member; never restart all k3s servers at once. Keep the server count odd for etcd quorum; even server counts do not improve failure tolerance.
- `diskSize` only affects newly built base images. Existing `/var/lib/vms/<name>/disk.qcow2` files are never resized or replaced; applying a new `diskSize` requires stopping the VM and resetting its state (destructive, see below).
- Resetting a VM is destructive and is only a normal recovery path for joiners `kube-2` and `kube-3`. Reset one joiner at a time only after confirming the other two servers are healthy, and never start a replacement while its old Kubernetes Node or old embedded-etcd member remains:
  1. On the host, stop the VM service and verify it is inactive before deleting any files:

     ```sh
     sudo systemctl stop vm-kube-2.service
     systemctl is-active vm-kube-2.service
     ```

     `is-active` must report `inactive` before continuing.
  2. Remove the old Kubernetes Node from a surviving server context:

     ```sh
     export KUBECONFIG="$HOME/.kube/homelab.yaml"
     kubectl delete node kube-2
     ```

     K3s normally removes the Node's etcd member when the Node object is deleted. On a surviving server (for example `kube-3`), verify the embedded-etcd member list before starting the replacement. `etcdctl` is not bundled by k3s in this repo; provide a matching `etcdctl` on the surviving server and use the k3s etcd certificates:

     ```sh
     etcdctl --endpoints=https://127.0.0.1:2379 \
       --cacert=/var/lib/rancher/k3s/server/tls/etcd/server-ca.crt \
       --cert=/var/lib/rancher/k3s/server/tls/etcd/client.crt \
       --key=/var/lib/rancher/k3s/server/tls/etcd/client.key \
       member list
     ```

     If the old `kube-2` member is still listed, remove it with the same connection flags using `member remove <member-id>` (official k3s/etcd member removal), then repeat `member list` to verify only the remaining healthy servers remain. If unsure, follow the official k3s docs at https://docs.k3s.io/datastore/ha-embedded and https://docs.k3s.io/datastore/backup-restore before proceeding. Do not start the fresh joiner until the stale member is gone.
  3. With the VM still stopped, delete its state directory so both disk and EFI vars are regenerated from the current base image: `sudo rm -rf /var/lib/vms/kube-2`.
  4. Start `sudo systemctl start vm-kube-2.service`. The fresh guest generates a new SSH host key; comin/k3s may fail until it is rekeyed.
  5. Clear stale known-hosts entries (`ssh-keygen -R kube-2` and `ssh-keygen -R 10.0.0.12`), read the new guest host key, replace the existing `&kube-2` anchor value in `.sops.yaml` (do not append duplicate anchors; the `key_groups` reference stays), run `sops updatekeys --yes secrets/homelab.yaml`, and merge the PR. Comin applies the updated secret and k3s joins `kube-1` using its configured `serverAddr`.
  6. Verify `kubectl get nodes`, verify the etcd member list shows three healthy members again, and verify Flux and workloads are healthy before touching another server.
- Do not reset `kube-1` standalone. `kube-1` has `clusterInit = true` and no `serverAddr`; wiping its disk starts a fresh embedded-etcd cluster and breaks `kube-2`/`kube-3`.
  - There is no tested in-repo snapshot restore runbook yet. K3s default local snapshots live under `/var/lib/rancher/k3s/server/db/snapshots` on the guest disk; they are not a backup, they are lost with the VM disk, and no off-host backup is configured. If restoring from an embedded-etcd snapshot, use the complete official k3s backup/restore procedure end-to-end, including coordinated stopping of all servers, token handling, restoring on `kube-1` with `--cluster-reset --cluster-reset-restore-path`, and peer state handling for the other servers. See https://docs.k3s.io/datastore/backup-restore and https://docs.k3s.io/datastore/ha-embedded. Do not improvise a partial restore from this repo.
  - The documented fallback for a lost `kube-1` is rebuilding all three nodes together:
    1. Stop all three VM services on the host and verify each reports `inactive`: `sudo systemctl stop vm-kube-1.service vm-kube-2.service vm-kube-3.service`, then `systemctl is-active vm-kube-1.service vm-kube-2.service vm-kube-3.service`.
    2. Remove all three state directories `/var/lib/vms/kube-1`, `/var/lib/vms/kube-2`, and `/var/lib/vms/kube-3` while all VMs are stopped. This destroys all etcd data and old SSH host keys.
    3. Before booting the wiped VMs, clear stale known-hosts entries for all three guest names and IPs (`ssh-keygen -R kube-1`, `ssh-keygen -R kube-2`, `ssh-keygen -R kube-3`, and the matching `10.0.0.11`/`12`/`13` entries). Then start each VM briefly so the fresh image generates its new SSH host key; collect `root@kube-1`, `root@kube-2`, and `root@kube-3` keys, using `-o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no` as an extra guard during collection. During this window comin/k3s may fail or retry because the new keys cannot decrypt the old secrets; sshd is still available.
    4. Stop all three VM services again after collecting the keys.
    5. Replace the values of the existing `&kube-1`, `&kube-2`, and `&kube-3` anchors in `.sops.yaml` (do not append duplicates), run `sops updatekeys --yes secrets/homelab.yaml`, and merge the PR. Do not delete or reseed the VM disks after rekeying or the SSH host keys will change again; host comin rebuilding base images does not update existing copy-once disks. The rekeyed secrets reach the existing guest disks when guest comin pulls the merged repo and switches each guest closure.
    6. Start only `vm-kube-1.service` first and wait for `kube-1` to be Ready and Flux to be Ready on the fresh cluster.
    7. Start `vm-kube-2.service` and then `vm-kube-3.service`, one at a time; verify nodes, the etcd member list, Flux, and hello workloads.
- When removing a node, use this order: on the host stop `vm-<name>.service` and verify it is `inactive`; on a surviving server remove its embedded-etcd member and verify the member list (using the member list/removal procedure above); run `kubectl delete node <name>`; remove the node from `guests/`, `flake.nix`, `homelab.guests`, and `.sops.yaml` (delete its anchor and `key_groups` reference) and rekey with `sops updatekeys --yes secrets/homelab.yaml`; then clean up `/var/lib/vms/<name>/` after the host switch applies. Do not leave the guest running, remove config before the etcd/Node cleanup, or revoke the recipient before the VM and Node are dealt with.
- Per-guest resource values in `homelab.vm` are `vcpu`, `mem`, `diskSize`, `cpuQuota`, and `memoryHigh`. The current kube nodes use `cpuQuota = 150` and `memoryHigh = 2800` MiB. `CPUWeight=50` and `IOWeight=50` are fixed host-wide settings in `modules/vm-host.nix`, not per-guest `homelab.vm` options. `MemoryHigh` is a soft throttle, not a hard kill limit, to leave CPU/RAM for the WSL host and Windows. Do not rely on fixed values when adding nodes.
- TAP devices are created declaratively with `systemd.network.netdevs` (`Kind = "tap"`, `tapConfig.User = "vms"`, `tapConfig.Group = "kvm"`). Networking, NAT, and `networking.hosts` are configured by `modules/vm-host.nix`; the host bridge uses `network.nix` so it cannot disagree with guest networking.
- The NixOS modules contain no runtime shell scripts. Disk seeding uses direct `ExecStartPre` commands; Flux bootstrap uses k3s manifests and a sops template. Only operator scripts live in `scripts/`.

### Flux bootstrap

`kube-1` imports `guests/k3s-bootstrap.nix`. It uses `services.k3s.manifests` to place pinned `gotk-components.yaml` and `gotk-sync.yaml` from the `k8s` flake input in the k3s manifests directory. A `sops.templates` render provides the `flux-system/sops-age` Secret YAML, symlinked into the manifests directory with tmpfiles. Numeric names keep ordering: components, namespace, and CRDs (`00-gotk-components.yaml`) precede the sops secret (`01-sops-age.yaml`), which precedes sync (`02-gotk-sync.yaml`).

The `sops.templates."flux-sops-age"` template sets `restartUnits = [ "k3s.service" ]`, so changing the rendered secret triggers k3s on `kube-1` to restart and re-read the manifests. For a normal value update, edit `secrets/homelab.yaml` (keep `flux_sops_age_key` a single-line private key, not a multi-line age key file with comments), merge the PR, and let comin apply it; no host switch or manual VM restart is needed. For a full age identity rotation, add the new public key to the `k8s` repo `.sops.yaml`, run `sops updatekeys --yes clusters/homelab/apps/hello/secret.yaml` (or pass every SOPS-encrypted file under `clusters/`) in the k8s repo, update the single-line private key in gitops, merge, and verify Flux can decrypt before removing the old recipient. If a manual re-read is ever needed for recovery, `ssh root@kube-1 systemctl restart k3s` is the guest-side fallback.

The `k8s` input is pinned in `flake.lock`; refresh it with `just update-k8s` (not `just update`). After merging that PR, comin on `kube-1` applies the new pinned manifests through its normal closure switch; no host switch is required. Kubernetes apps are GitOps: images are built by `oojhome/containers` and pushed to GHCR, manifests live in `oojhome/k8s`, and Flux reconciles the apps path on `main`. Flux does not manage `flux-system`, so there is only one owner.

## Adding or editing kube nodes

Every kube guest currently runs as a k3s server with embedded etcd; there is no agent or worker-only role in `guests/kube.nix`. Keep the server count odd. Adding one server to the current 3-server cluster creates an even 4-member etcd group, which does not improve failure tolerance and is not recommended; add two servers together (one at a time) so the final count is odd.

To add two server nodes, for example `kube-4` and `kube-5`:

1. Create `guests/kube-4.nix` and `guests/kube-5.nix` with `imports = [ ./kube.nix ];`, set each `networking.hostName`, and declare explicit `homelab.vm` values (`ip`, `mac`, `vcpu`, `mem`, `diskSize`, `cpuQuota`, `memoryHigh`). Choose unique IPs and MACs. Do not set `gateway`, `prefixLength`, or `dns` per guest; those come from `network.nix`. Only `kube-1` imports `k3s-bootstrap.nix` and sets `services.k3s.clusterInit = true`. Joiners set `services.k3s.serverAddr = "https://10.0.0.11:6443";`.
2. Add explicit `nixosConfigurations.kube-4` and `nixosConfigurations.kube-5` entries in `flake.nix`. There is no `mapAttrs` node factory. Keep each attr name equal to `networking.hostName` unless you also set `services.comin.hostname`.
3. Add both `"kube-4"` and `"kube-5"` to `homelab.guests` in `hosts/homelab-wsl/default.nix`.
4. Merge the first PR so the host creates and starts the new VMs; read their SSH host keys with `ssh root@kube-4 cat /etc/ssh/ssh_host_ed25519_key.pub` and the same for `kube-5`. Add new `&kube-4` and `&kube-5` anchors under `.sops.yaml` `keys`, add `*kube-4` and `*kube-5` under `creation_rules.key_groups.age`, run `sops updatekeys --yes secrets/homelab.yaml`, and merge that PR so comin can apply the k3s config on each new guest.
5. Watch etcd and quorum. Add servers one at a time, verify the etcd member list and control-plane health after each addition, and finish with an odd server count. If you truly add only one extra server to a 3-node cluster, you have a 4-member etcd cluster (even), so plan a second addition promptly or remove a node.

Editing a node means changing only its explicit `guests/kube-N.nix` values, the matching flake entry when renaming/changing hostname, and `homelab.guests` when adding/removing. If you change `kube-1`'s IP or role, update the joiner `serverAddr` strings, any bootstrap scripts/addresses, and re-check `kubeconfig.sh` output; the script derives both the bootstrap guest name (`clusterInit = true`) and its IP from the flake configuration. Removing a server follows the removal order above: stop and verify `vm-<name>.service` inactive, remove its etcd member, delete its Kubernetes Node, remove its config and `.sops.yaml` anchor/reference, rekey, and clean state after the host switch.

## Secrets

Secrets are managed with `sops-nix` and encrypted in `secrets/homelab.yaml` using SOPS native SSH-key age support. Only the k3s guests import sops-nix; `homelab-wsl` has no host secrets and no sops wiring.

### Adding or editing secrets

1. Edit the encrypted file in the dev shell with the admin key:

   ```sh
   nix develop . --command just edit-secrets
   ```

   Never commit plaintext secrets.
2. Declare the secret on the guest, for example `sops.secrets.my_secret = { };` in `guests/kube.nix` or a node module. `modules/secrets.nix` supplies the default encrypted file and derives the host key path from `services.openssh.hostKeys`.
3. Reference the decrypted file through `config.sops.secrets.my_secret.path` (which resolves under `/run/secrets/`). If a service reads it at startup, add that service to `restartUnits` on the secret (the existing `k3s_cluster_token` restarts `k3s.service`). For rendered templates, set `restartUnits` on `sops.templates.<name>` as done for `flux-sops-age`.

For a guest's SSH host key, add a named anchor under `.sops.yaml` `keys` and reference it under `creation_rules.key_groups.age`; appending a raw public key elsewhere or leaving an unused anchor does not grant access. When a guest is reset or replaced, replace its existing anchor value and keep its `key_groups` reference; when a node is removed, delete both its anchor and reference (old anchor cleanup), keep the admin and remaining guest keys, and run:

```sh
sops updatekeys --yes secrets/homelab.yaml
```

Commit both `.sops.yaml` and `secrets/homelab.yaml` in a PR. On a fresh boot the guest generates its SSH host key on its writable disk, so that key must be enrolled before the guest can decrypt any secrets. The admin key can decrypt and rekey everything; back it up offline.

### Current secrets and caveats

`.sops.yaml` currently lists these raw SSH public-key recipients:

- the admin user's SSH Ed25519 key (`~/.ssh/id_ed25519.pub`) for editing secrets locally;
- the `kube-1/2/3` guest SSH Ed25519 keys for decrypting secrets inside each VM.

`secrets/homelab.yaml` holds:

- `k3s_cluster_token`: shared k3s cluster token;
- `flux_sops_age_key`: cluster age key used by Flux for SOPS-encrypted Kubernetes secrets, stored as a single-line key so the rendered Secret YAML is valid.

`modules/secrets.nix` derives the ed25519 host key path from `config.services.openssh.hostKeys` and passes it to `sops.age.sshKeyFile`; there is no key conversion and no `/var/lib/sops-nix` age key.

Security caveats:

- All listed guest recipients share the same encrypted file. Every kube guest can decrypt both `k3s_cluster_token` and `flux_sops_age_key`; compromise of any guest host key exposes both. This is broad trust rather than least privilege; split secrets or use separate recipient sets if guest trust levels diverge.
- Rotating `k3s_cluster_token` is not documented here and has no tested runbook; changing it requires coordinated updates and rejoin/rebuild of all servers, not just a secret edit and rolling restart.
- Admin-key rotation has no tested runbook; generating and rolling a new admin key requires updating `adminKey` in `flake.nix`, guest authorized keys, the `&admin` anchor and `key_groups` entry in `.sops.yaml`, rekeying `secrets/homelab.yaml`, and updating the offline backup together.
- K3s secrets-at-rest encryption is not configured. Kubernetes Secrets are stored in etcd without an encryption provider config; enable k3s secrets encryption and manage the encryption key separately if stronger at-rest protection is needed.

comin reads the public `gitops` repo over HTTPS and needs no Git credentials. If the repo is ever made private, comin's remote `auth.access_token_path` needs a sops-nix secret path, but `homelab-wsl` currently has no sops wiring. Re-add `inputs.sops-nix.nixosModules.sops`, import `modules/secrets.nix` on the host, and add a host SSH public key recipient to `.sops.yaml` `keys` and `key_groups`, then run `sops updatekeys --yes secrets/homelab.yaml` before enabling token auth.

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
