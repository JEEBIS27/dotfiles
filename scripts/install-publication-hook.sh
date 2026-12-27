#!/usr/bin/env bash
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"
common=$(git rev-parse --path-format=absolute --git-common-dir)
hook="$common/hooks/pre-push"
if git config --get core.hooksPath >/dev/null; then
    echo "Custom core.hooksPath in use. Keep the existing hooks and integrate the guard manually." >&2
    exit 1
fi
if [[ -L "$hook" ]] || { [[ -e "$hook" ]] && ! cmp -s scripts/pre-push "$hook"; }; then
    echo "An existing pre-push hook needs manual integration. Nothing replaced." >&2
    exit 1
fi

# Keep the reviewed checker and its tools available across branch changes and GC.
nix --extra-experimental-features 'nix-command flakes' build \
    --no-write-lock-file --out-link "$common/jeebis-publication-guard" \
    "git+file://$root#publication-guard"
mkdir -p "$common/hooks"
install -m 0755 scripts/pre-push "$hook"
echo "Installed the pre-push check for this repository."
