#!/usr/bin/env bash
set -euo pipefail
tester="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)/repo-template/.agents/skills/harness-cycle/scripts/run-tester.sh"
repo="$(mktemp -d "${TMPDIR:-/tmp}/sg-r0-XXXXXXXX")"
trap '[[ "$repo" == "${TMPDIR:-/tmp}"/sg-r0-???????? ]] && rm -rf -- "$repo"' EXIT
unset EF_HARNESS EF_TESTER_CMD
check_red() {
  local rc=0 result has_log=2
  result="$(bash "$tester" --repo "$repo" --card-id AB-801 --demand-type Bug --phase r0-red --test-cmd "$1" 2>&1)" || rc=$?
  if [ -f "$repo/.agent-pack/evidencias/AB-801/r0-red.log" ]; then has_log=0; fi
  if [ "$rc" -ne "$2" ] || [ "$has_log" -ne "$2" ]; then
    echo "Unexpected R0 result for $1 (expected $2, got $rc). $result" >&2
    exit 1
  fi
}
check_red './sg_demo_missing_command.exe' 2
check_red "echo 'R0-FAIL: AB-801'; exit 1" 0
check_red "echo 'No tests found'; exit 1" 2
check_red "echo 'R0-FAIL: AB-801'; exit 0" 2
check_red "echo 'R0-FAIL: AB-801'; exit 2" 2
check_red "echo 'R0-FAIL: AB-8010'; exit 1" 2
check_red "echo 'error: R0-FAIL: AB-801'; exit 1" 2
echo 'R0-RED passed (7 cases)'
