#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
if [[ ! -e /etc/NIXOS ]]; then
  echo 'NixOSの移行先PCで実行してください。' >&2
  exit 1
fi
if [[ $(id -un) != jeebis ]]; then
  echo 'jeebisとして実行してください。' >&2
  exit 1
fi
mode=${1:-build}
# Nix can treat a malformed Git URL as a plain filesystem path. Escape the
# checkout path byte-wise so spaces, query delimiters and Nix syntax stay data.
dotfiles_git_url() {
  local LC_ALL=C path=$1 i ch
  printf 'git+file://'
  for ((i = 0; i < ${#path}; i++)); do
    ch=${path:i:1}
    case $ch in
      [a-zA-Z0-9/_.~-]) printf '%s' "$ch" ;;
      *) printf '%%%02X' "'$ch" ;;
    esac
  done
}
if [[ $(git -C "$repo" rev-parse --show-toplevel) != "$repo" ]] ||
   ! git -C "$repo" ls-files --error-unmatch -- flake.nix flake.lock >/dev/null; then
  echo 'Git で管理された dotfiles のルートと flake ファイルを確認してください。' >&2
  exit 1
fi
dotfiles_git=$(dotfiles_git_url "$repo")
# Tide can report a local validation without handling the PAM conversation.
# Headless builds and initial installs use the existing sudo path.
validate_terminal() {
  local helper=/etc/profiles/per-user/jeebis/bin/tide-auth
  if [[ -t 0 && -x $helper && -S ${XDG_RUNTIME_DIR:-/run/user/$UID}/tide-island/activity.sock ]]; then
    "$helper" "$mode"
  fi
}
case "$mode" in
  setup)
    validate_terminal
    if sudo test -e /etc/nixos/flake.nix; then
      echo '/etc/nixos/flake.nix は既にあります。既存flakeへの手動統合が必要です。' >&2
      exit 1
    fi
    sudo test -f /etc/nixos/configuration.nix
    sudo cp -a /etc/nixos "/etc/nixos.backup-$(date +%Y%m%d-%H%M%S)"
    sudo tee /etc/nixos/flake.nix >/dev/null <<NIX
{
  inputs.dotfiles.url = "$dotfiles_git";
  outputs = { dotfiles, ... }: {
    nixosConfigurations.jeebis = dotfiles.inputs.nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [ ./configuration.nix dotfiles.nixosModules.personal ]
        ++ (if builtins.pathExists ./jeebis-boot.nix then [ ./jeebis-boot.nix ] else []);
    };
  };
}
NIX
    action=build
    ;;
  build) action=build ;;
  switch) action=switch ;;
  sync)
    git -C "$repo" pull --ff-only
    action=switch
    ;;
  *) echo '使い方: bash scripts/nixos.sh {setup|build|switch|sync}' >&2; exit 2 ;;
esac
# Resolve inputs as the logged-in user, without elevating Git or Nix evaluation.
# Preserve /etc/nixos ownership: build from a private writable snapshot instead.
state=$(mktemp -d)
trap 'rm -rf -- "$state"' EXIT
work="$state/nixos"
mkdir -p "$work"
cp -r /etc/nixos/. "$work/"
chmod -R u+w "$work"
# Keep a reproducible pin to HEAD. --output-lock-file writes the overridden
# lock while preserving the host's original input (including older path URLs).
resolve_dotfiles() {
  local head changes
  head=$(git -C "$repo" rev-parse --verify 'HEAD^{commit}')
  build_dotfiles="$dotfiles_git?rev=$head"
  nix --extra-experimental-features 'nix-command flakes' \
    flake update dotfiles --flake "path:$work" --override-input dotfiles "$build_dotfiles" \
    --output-lock-file "$state/dotfiles.lock"
  JEEBIS_LOCK="$state/dotfiles.lock" JEEBIS_REV="$head" JEEBIS_URL="${dotfiles_git#git+}" \
    nix --extra-experimental-features 'nix-command flakes' eval --impure --expr '
      let
        lock = builtins.fromJSON (builtins.readFile (builtins.getEnv "JEEBIS_LOCK"));
        input = lock.nodes.${lock.nodes.${lock.root}.inputs.dotfiles}.locked;
      in
      assert input.type == "git" && input.rev == builtins.getEnv "JEEBIS_REV"
        && input.url == builtins.getEnv "JEEBIS_URL";
      true' >/dev/null
  mv -- "$state/dotfiles.lock" "$work/flake.lock"

  # Local edits apply to this build only. A Git worktree input contains files
  # from the index with their current contents, never the raw checkout.
  changes=$(git -C "$repo" status --porcelain --untracked-files=no)
  if [[ -n $changes ]]; then
    build_dotfiles=$dotfiles_git
    echo 'Git の追跡済み編集を今回のビルドに使用します。ロックファイルには HEAD を記録します。' >&2
  fi
}
resolve_dotfiles
snapshot_checkout() {
  local source=$1 destination=$2
  mkdir -p "$destination"
  (
    cd "$source"
    # Git's excludes apply only to untracked files. A nested Cargo workspace
    # can leave gigabytes of artifacts outside the root .gitignore rules.
    git ls-files -z --cached --others --exclude-standard --deduplicate \
      --exclude='target/' --exclude='*.o' | while IFS= read -r -d '' name; do
      if [[ -f $name || -L $name ]]; then printf '%s\0' "$name"; fi
    done | tar --null -T - -cf -
  ) | tar -xf - -C "$destination"
}
mejiro_override=()
mejiro_source_file="${XDG_CONFIG_HOME:-$HOME/.config}/jeebis/mejiro-source"
engine_source_file="${XDG_CONFIG_HOME:-$HOME/.config}/jeebis/mejiro-engine-source"
if [[ -f $mejiro_source_file ]]; then
  IFS= read -r mejiro_source < "$mejiro_source_file"
  if [[ $mejiro_source != /* || ! -f $mejiro_source/nix/inline-launcher.nix ]]; then
    printf 'Mejiro IMEのソースを確認してください: %s\n' "$mejiro_source_file" >&2
    exit 1
  fi
  # Include uncommitted source and fonts while excluding build caches and vendor data.
  snapshot_checkout "$mejiro_source" "$state/mejiro"
  mejiro_override+=(--override-input dotfiles/mejiroime "path:$state/mejiro")
fi
if [[ -f $engine_source_file ]]; then
  IFS= read -r engine_source < "$engine_source_file"
  if [[ $engine_source != /* || ! -f $engine_source/src/lib.rs || ! -f $engine_source/Cargo.toml ]]; then
    printf 'Mejiro Engineのソースを確認してください: %s\n' "$engine_source_file" >&2
    exit 1
  fi
  snapshot_checkout "$engine_source" "$state/mejiro-engine"
  mejiro_override+=(--override-input dotfiles/mejiro-engine "path:$state/mejiro-engine")
fi
# Protect the first build too, before the new NixOS unit is activated.
nix_daemon_memory_max=$(systemctl show nix-daemon.service --property=MemoryMax --value)
if [[ $nix_daemon_memory_max == infinity ]]; then
  validate_terminal
  sudo systemctl set-property --runtime nix-daemon.service MemoryHigh=55% MemoryMax=65%
fi
# Elevate activation/profile operations, not evaluation or source fetching.
if [[ $action == switch ]]; then validate_terminal; fi
nixos-rebuild "$action" --sudo --flake "path:$work#jeebis" \
  --override-input dotfiles "$build_dotfiles" \
  --max-jobs 1 --cores 2 \
  --option experimental-features 'nix-command flakes' "${mejiro_override[@]}"
# Keep the integration lock for subsequent invocations after a successful build.
validate_terminal
sudo install -m 644 "$work/flake.lock" /etc/nixos/flake.lock

if [[ $action == switch && -f $mejiro_source_file ]]; then
  config_home=${XDG_CONFIG_HOME:-$HOME/.config}
  data_home=${XDG_DATA_HOME:-$HOME/.local/share}
  state_home=${XDG_STATE_HOME:-$HOME/.local/state}
  legacy="$HOME/.local/libexec/mejiroime"
  old_files=()
  for addon in mejiroime mejiro-candidate-ui; do
    file="$data_home/fcitx5/addon/$addon.conf"
    if [[ -f $file ]] && grep -Fq "Library=$legacy/candidate-appearance-" "$file"; then
      old_files+=("$file")
    fi
  done
  file="$config_home/systemd/user/mejiroime.service.d/90-local-mejiro-strokes.conf"
  if [[ -f $file ]] && grep -Fq "ExecStart=\"$legacy/mejiro-server-" "$file"; then
    old_files+=("$file")
  fi
  if (( ${#old_files[@]} )); then
    mkdir -p "$state_home/jeebis"
    backup=$(mktemp -d "$state_home/jeebis/mejiro-legacy.XXXXXX")
    mv -- "${old_files[@]}" "$backup/"
    printf '旧Mejiro IMEの上書き設定を退避しました: %s\n' "$backup"
  fi
  systemctl --user daemon-reload
  systemctl --user restart mejiroime.service fcitx5.service
fi
