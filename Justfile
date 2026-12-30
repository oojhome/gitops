set positional-arguments

# Show available recipes
default:
    @just --list

# Format all Nix files in the repository
format:
    treefmt --walk git

# Run static analysis and linting
lint:
    statix check
    deadnix --fail .

# Validate flake outputs (skip OpenWrt package until its evaluation is fixed)
check:
    nix eval .#nixosConfigurations --apply 'builtins.mapAttrs (_: c: c.config.system.build.toplevel.drvPath)'
    nix eval .#devShells.x86_64-linux.default.drvPath

# Run all verification checks
test: check lint

# Internal: apply a host configuration without prompting (used by future automation)
_switch host:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "$1" = "homelab" ] && [ ! -f "hosts/homelab/hardware-configuration.nix" ] && [ -f /etc/nixos/hardware-configuration.nix ]; then
      cp /etc/nixos/hardware-configuration.nix "hosts/homelab/hardware-configuration.nix"
      git add "hosts/homelab/hardware-configuration.nix"
    fi
    exec nh os switch ".#$1"

# Switch the current host (bootstrap/recovery only; prefer merging to main)
switch host:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "WARNING: manual deployment bypasses the reviewed GitOps workflow." >&2
    echo "Prefer merging to main. Use this only for bootstrap or recovery." >&2
    if ! read -r -p "Type 'yes' to switch '$1' manually: " answer || [ "$answer" != "yes" ]; then
      echo "Aborted." >&2
      exit 1
    fi
    exec just _switch "$1"

# Check commit messages follow Conventional Commits
commits range="origin/main..HEAD":
    cog check --ignore-merge-commits --ignore-fixup-commits {{range}}

# Edit encrypted host secrets
edit-secrets file="secrets/homelab.yaml":
    #!/usr/bin/env bash
    set -euo pipefail
    sops "{{file}}" || test $? -eq 200

# Refresh local kubeconfig from the bootstrap node
kubeconfig:
    #!/usr/bin/env bash
    set -euo pipefail
    bootstrap_node="$(nix eval --impure --raw --expr '
      let
        inventory = import ./guests/inventory.nix;
        name = builtins.head (builtins.filter (n: inventory.nodes.${n}.bootstrap or false) (builtins.attrNames inventory.nodes));
      in
      "${name} ${inventory.nodes.${name}.ip}"
    ')"
    read -r host ip <<< "$bootstrap_node"
    mkdir -p "$HOME/.kube"
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    # VM host keys live on their disks; skip TOFU for local bridge guests.
    ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "root@${host}" cat /etc/rancher/k3s/k3s.yaml > "$tmp"
    sed "s#https://127.0.0.1:6443#https://${ip}:6443#" "$tmp" > "$HOME/.kube/homelab.yaml"
    chmod 600 "$HOME/.kube/homelab.yaml"

# Show cluster, Flux, and hello status
status:
    #!/usr/bin/env bash
    set -euo pipefail
    export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/homelab.yaml}"
    kubectl get nodes -o wide
    kubectl -n flux-system get pods
    kubectl -n hello get pods -o wide
    flux get kustomizations

# Switch the WSL host and wait for k3s, Flux, and hello to come up
bootstrap:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -f "$HOME/.ssh/id_ed25519" ]; then
      echo "Missing ~/.ssh/id_ed25519 (admin SSH key); restore it before bootstrapping." >&2
      exit 1
    fi
    just switch homelab-wsl
    echo "Waiting for nodes, Flux bootstrap, and hello..."
    node_count="$(nix eval --impure --raw --expr 'let nodes = (import ./guests/inventory.nix).nodes; in builtins.toString (builtins.length (builtins.filter (n: nodes.${n} ? bootstrap) (builtins.attrNames nodes)))')"
    nodes_ready=false
    for _ in $(seq 1 120); do
      if just kubeconfig >/dev/null 2>&1 &&
        KUBECONFIG="$HOME/.kube/homelab.yaml" kubectl get nodes --no-headers 2>/dev/null |
          awk -v want="$node_count" '$2 == "Ready" { n++ } END { exit (n == want ? 0 : 1) }'; then
        nodes_ready=true
        break
      fi
      sleep 5
    done
    if [ "$nodes_ready" != true ]; then
      KUBECONFIG="$HOME/.kube/homelab.yaml" kubectl get nodes -o wide >&2 || true
      echo "Timed out waiting for ${node_count} Ready nodes." >&2
      exit 1
    fi

    flux_ready=false
    for _ in $(seq 1 60); do
      if KUBECONFIG="$HOME/.kube/homelab.yaml" kubectl -n flux-system wait kustomization/flux-system \
        --for=condition=Ready --timeout=5s >/dev/null 2>&1; then
        flux_ready=true
        break
      fi
      sleep 5
    done
    if [ "$flux_ready" != true ]; then
      echo "Timed out waiting for Flux to become Ready." >&2
      exit 1
    fi

    if ! KUBECONFIG="$HOME/.kube/homelab.yaml" kubectl -n hello rollout status deployment/hello --timeout=300s; then
      echo "Timed out waiting for hello rollout." >&2
      exit 1
    fi
    just status

# Update flake.lock dependencies other than the pinned k8s bootstrap snapshot
update:
    nix flake update nixpkgs deploy-rs dotfiles git-hooks openwrt-imagebuilder sops-nix wsl

# Refresh the k8s bootstrap manifest snapshot in flake.lock
update-k8s:
    nix flake update k8s

# Deploy a full VM with deploy-rs (skips flake checks due the known OpenWrt issue)
deploy target:
    deploy --skip-checks .#{{target}}

# Build a package (e.g. just build openwrt)
build target:
    nix build .#{{target}}

# Clean old Nix generations and garbage
clean:
    nh clean all
