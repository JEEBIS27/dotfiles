# Run from this checkout or any of its subdirectories.
set shell := ["bash", "-euc"]

# Show available commands.
default:
    @"{{just_executable()}}" --list

# Import reviewed Tide GUI preferences before switch/commit.
tide-import:
    nix --extra-experimental-features 'nix-command flakes' shell "git+file://$PWD#python3" -c python3 scripts/tide-config.py import files/desktop/tide-preferences.json

# Install/apply the configuration for this OS.
switch:
    @bash scripts/manage.sh switch

# Build without activating (NixOS first run also prepares /etc/nixos).
build:
    @bash scripts/manage.sh build

# Pull configuration changes, then apply them. Keep package pins unchanged.
sync:
    @bash scripts/manage.sh sync

# Refresh the shared PC Nixpkgs pin, then apply.
update-apps:
    nix --extra-experimental-features 'nix-command flakes' flake update nixpkgs-apps
    @bash scripts/manage.sh switch

# Sign in to the 1Password desktop app and check CLI integration.
op-auth:
    @bash scripts/auth.sh op

# Configure GitHub HTTPS access using a token reference stored in 1Password.
git-auth reference="":
    @bash scripts/auth.sh git {{quote(reference)}}

# Keep the browser/device login available without 1Password.
git-auth-web:
    gh auth login --hostname github.com --git-protocol https --web
    gh auth setup-git

# Run GitHub CLI with the token from 1Password (for example: just gh repo list).
[positional-arguments]
gh *args:
    @bash scripts/auth.sh gh "$@"

# Create or reauthorize gdrive / onedrive; defaults to both.
rclone-auth remote="all":
    @bash scripts/auth.sh rclone {{quote(remote)}}

# Start configured cloud mounts after login (does not restart active mounts).
rclone-start:
    systemctl --user start rclone-gdrive rclone-onedrive

# Show login status without displaying credentials.
auth-status:
    @bash scripts/auth.sh status

# Enroll a fingerprint later (also: list, verify, delete).
fingerprint action="enroll" finger="":
    @bash scripts/fingerprint.sh {{quote(action)}} {{quote(finger)}}

# Show the detected OS without building or activating anything.
host:
    @bash scripts/manage.sh host

# NixOS only: back up /etc/nixos, create the integration flake and build.
setup:
    @bash scripts/manage.sh setup

# Installer routing tests; never activate the host.
test:
    python3 scripts/check-manage.py
    python3 scripts/check-auth.py
    python3 scripts/check-tide-auth.py
    python3 scripts/check-pc-approval.py
    python3 scripts/check-phone-link.py
    python3 scripts/check-phone-peers.py
    python3 scripts/check-phone-switch.py
    python3 scripts/test-phone-publication.py

# Install or refresh the repository-local pre-push check from the reviewed checkout.
install-publication-hook:
    bash scripts/install-publication-hook.sh

# Run the installed hook against all local branches and tags, without contacting a remote.
check-push:
    #!/usr/bin/env bash
    set -euo pipefail
    updates=$(mktemp)
    trap 'rm -f "$updates"' EXIT
    oid=$(git hash-object --stdin </dev/null)
    git for-each-ref --format="%(refname) %(objectname) %(refname) ${oid//?/0}" refs/heads refs/tags > "$updates"
    git hook run --to-stdin="$updates" pre-push -- local-check local-check

# Check the index and commit history for private metadata and Jeebis Remote data.
[positional-arguments]
check-publication *args:
    python3 scripts/check-phone-publication.py "$@"

# Check installer shell syntax without modifying files.
lint:
    bash -n scripts/manage.sh scripts/nixos.sh scripts/auth.sh scripts/git-credential-op.sh
    bash -n scripts/install-publication-hook.sh
    sh -n scripts/pre-push

# Also check the index and outgoing history when running from a Git checkout.
check: lint test
    @if [ -e .git ]; then python3 scripts/check-phone-publication.py; fi

# NixOS only: prepare local signing keys and an opt-in boot module; no activation.
prepare-tpm:
    @bash scripts/tpm.sh prepare

# NixOS only: register TPM after signed boot + Secure Boot have been verified.
enroll-tpm:
    @bash scripts/tpm.sh enroll
