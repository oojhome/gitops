# homelab

Nix flake for my homelab infrastructure and OpenWrt images.

The previous homelab configuration is preserved on the `archive` branch.

## Layout

- `.githooks/` — optional local git hooks
- `.github/workflows/` — CI checks
- `img/linksys-mx2000/` — OpenWrt image definition for the Linksys MX2000
- `flake.nix` — packages, dev shell, checks, formatter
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
| `just hooks` | Enable the local conventional-commit hook |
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

3. Enter the dev shell and enable hooks:

   ```sh
   cd ~/homelab
   nix develop
   just hooks
   ```

4. Build a package:

   ```sh
   just build openwrt
   ```

## Conventions

Commits must follow [Conventional Commits](https://www.conventionalcommits.org/), for example:

```text
feat: add openwrt package
fix: correct image profile
docs: describe bootstrap steps
```

CI checks the commits in each pull request and `main` push. Enable the local hook once per clone with `just hooks`; run `just commits` to check a range manually (defaults to `origin/main..HEAD`).
