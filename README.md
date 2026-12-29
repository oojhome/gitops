# homelab

Nix flake for my homelab infrastructure and OpenWrt images.

The previous homelab configuration is preserved on the `archive` branch.

## Layout

- `.github/workflows/` — CI checks
- `hosts/homelab/` — NixOS configuration for the bare-metal homelab host
- `hosts/homelab-wsl/` — NixOS-WSL configuration for running the homelab in WSL until bare metal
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
| `just switch <host>` | Switch the current machine to a host (`homelab` or `homelab-wsl`) |
| `just deploy` | Apply the current machine's host config (used by the deploy workflow) |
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
   git clone https://github.com/ujaandas/homelab.git ~/homelab
   exit
   ```

3. Enter the dev shell (this installs the git hooks):

   ```sh
   cd ~/homelab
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

## Automatic deployment

Merging a PR to `main` runs the `Deploy` workflow on a self-hosted runner on the homelab; it runs `just deploy`, which picks `homelab-wsl` when running under WSL and `homelab` on bare metal.

Bootstrap once:

1. Register a self-hosted GitHub Actions runner for `oojhome/gitops` on the homelab with the `homelab` label (in addition to `self-hosted`).
2. Enable the deploy job:

   ```sh
   nix run nixpkgs#gh -- variable set HOMELAB_DEPLOY_ENABLED -b true -R oojhome/gitops
   ```

Until that variable is set, the deploy job is skipped and merges do not queue deployments. Deploy jobs are serialized with the `deploy-homelab` concurrency group.

## Conventions

Commits must follow [Conventional Commits](https://www.conventionalcommits.org/), for example:

```text
feat: add openwrt package
fix: correct image profile
docs: describe bootstrap steps
```

CI checks the commits in each pull request and `main` push. Entering the dev shell installs the git hooks via Nix (`nixfmt`, `statix`, `deadnix`, and the commit-message check). Run `just commits` to check a range manually (defaults to `origin/main..HEAD`).
