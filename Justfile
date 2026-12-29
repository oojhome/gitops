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

# Validate flake syntax, inputs, and outputs
check:
    nix flake check --no-build

# Run all verification checks
test: check lint

# Check commit messages follow Conventional Commits
commits range="origin/main..HEAD":
    cog check --ignore-merge-commits --ignore-fixup-commits {{range}}

# Enable the local conventional-commit hook
hooks:
    git config core.hooksPath .githooks

# Update flake.lock dependencies
update:
    nix flake update

# Build a package (e.g. just build openwrt)
build target:
    nix build .#{{target}}

# Clean old Nix generations and garbage
clean:
    nh clean all
