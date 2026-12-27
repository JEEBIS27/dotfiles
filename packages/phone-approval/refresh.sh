#!/usr/bin/env bash
# ExecReload schedules this job outside the verifier's cgroup. Give the old
# terminal time to observe the final result before the new worker takes over.
set -euo pipefail
idle=0
while (( idle < 3 )); do
    sleep 1
    state=$(setpriv --reuid=jeebis --regid=users --clear-groups --no-new-privs \
        tide-phone status 2>/dev/null) || state=
    case "$state" in
        *" idle"|*" complete"|*" error"|*" denied"|*" expired") ((idle+=1)) ;;
        *) idle=0 ;;
    esac
done
exec systemctl try-restart tide-phone-gate.service
