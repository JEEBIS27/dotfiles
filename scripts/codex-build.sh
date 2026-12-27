#!/usr/bin/env bash
set -euo pipefail

if [[ $# -eq 0 ]]; then
  printf 'Usage: codex-build COMMAND [ARG ...]\n' >&2
  exit 2
fi

runtime_dir=${XDG_RUNTIME_DIR:?codex-build requires a systemd user session}
export CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS:-2}
lock="$runtime_dir/codex-build.lock"
build=(systemd-run --user --scope --quiet --slice=codex-build.slice
  --property=MemoryHigh=6G --property=MemoryMax=8G --property=CPUWeight=30
  -- "$@")

cli="${HOME:-}/.local/bin/tide-activity"
if [[ ! -x "$cli" || ! -S "$runtime_dir/tide-island/activity.sock" ]]; then
  exec flock --close "$lock" "${build[@]}"
fi

# The CLI is optional. Never consume the build's stdin, print its arguments or
# let a stalled desktop service block the build indefinitely.
report_build() {
  local helper=$1 id=$2 phase=$3 title=$4
  shift 4
  timeout --kill-after=.2 1 "$helper" "$phase" --category build --id "$id" \
    --app codex-build --title "$title" "$@" </dev/null >/dev/null 2>&1 || :
}

read_pressure() {
  local name value
  high=0
  killed=0
  while read -r name value; do
    case "$name" in
      high) high=$value ;;
      oom_kill) killed=$value ;;
    esac
  done 2>/dev/null < "$1" || :
}

# The slice counters survive a scope's exit. Compare with the values after
# acquiring the lock so pressure from an earlier build never counts twice.
watch_pressure() {
  local file=$1 helper=$2 id=$3 first_high=$4 first_killed=$5 warned=0 stopping=0
  # Take a final reading when a short build exits between samples.
  trap 'stopping=1' TERM
  while kill -0 "$$" 2>/dev/null; do
    sleep .7 & wait "$!"
    read_pressure "$file"
    if (( killed > first_killed )); then
      report_build "$helper" "$id" working 'メモリ不足でプロセスが停止しました'
      return
    elif (( high > first_high && !warned )); then
      report_build "$helper" "$id" working 'メモリ負荷を調整しながらビルド中'
      warned=1
    fi
    if (( stopping )); then return; fi
  done
}

run_locked() {
  local helper=$1 id=$2 group file high killed probe="" result=0
  shift 2
  report_build "$helper" "$id" working 'ビルド中'
  # codex-build.slice is a child of codex.slice. It may not exist until
  # systemd-run starts the first scope of the session.
  group=$(timeout 1 systemctl --user show -p ControlGroup --value -- -.slice 2>/dev/null) || group=
  if [[ "$group" == /* ]]; then
    file="/sys/fs/cgroup$group/codex.slice/codex-build.slice/memory.events"
    read_pressure "$file"
    watch_pressure "$file" "$helper" "$id" "$high" "$killed" </dev/null >/dev/null 2>&1 &
    probe=$!
  fi
  # Keep systemd-run in the foreground so interactive stdin and signals work.
  "$@" || result=$?
  if [[ -n "$probe" ]]; then
    kill "$probe" 2>/dev/null || :
    wait "$probe" 2>/dev/null || :
  fi
  return "$result"
}

activity="build-$$-${EPOCHREALTIME//./}"
finish_build() {
  local result=$?
  if (( result == 0 )); then
    report_build "$cli" "$activity" 'done' 'ビルド完了'
  else
    report_build "$cli" "$activity" 'done' 'ビルド失敗' --failed
  fi
}
trap finish_build EXIT
report_build "$cli" "$activity" working 'ビルドの順番待ち'
# Pass only the fixed function definitions as code. User arguments remain
# separate positional parameters, and flock closes its fd before launching Bash.
# If only the waiting wrapper is killed, cancel its queued flock as well.
setpriv --pdeathsig TERM flock --close "$lock" "$BASH" -c \
  "$(declare -f report_build read_pressure watch_pressure run_locked)"$'\n''run_locked "$@"' \
  codex-build "$cli" "$activity" "${build[@]}"
