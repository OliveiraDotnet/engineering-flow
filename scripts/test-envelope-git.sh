#!/usr/bin/env bash
set -euo pipefail
verifier="$(cd "$(dirname "$0")/.." && pwd)/tools/verify-envelope.sh"
root="$(mktemp -d)"
trap 'rm -rf -- "$root"' EXIT
repo="$root/repo"
spec="$root/TASK_SPEC.md"

assert_envelope() {
  local expected="$1" scenario="$2" result rc=0
  shift 2
  printf '%s\n' '<!-- ef:paths:begin -->' "$@" '<!-- ef:paths:end -->' > "$spec"
  result="$(bash "$verifier" --repo "$repo" --task-spec "$spec" --skip-evidence-check 2>&1)" || rc=$?
  if [ "$rc" -ne "$expected" ]; then
    echo "$scenario expected $expected, got $rc ($result)" >&2
    exit 1
  fi
  echo "PASS $scenario"
}

git init -q -b main "$repo"
src='origem antiga.txt'
dst='novo arquivo.txt'
printf content > "$repo/$src"
assert_envelope 10 'unborn protected' "$src"
git -C "$repo" switch -q -c feat/AB-601
assert_envelope 0 'unborn feature' "$src"

git -C "$repo" add -- "$src"
git -C "$repo" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m fixture
git -C "$repo" mv -- "$src" "$dst"
assert_envelope 11 'unauthorized source' "$dst"
assert_envelope 11 'unauthorized destination' "$src"
assert_envelope 0 'both authorized' "$src" "$dst"
git -C "$repo" switch -q --detach
assert_envelope 10 'detached' "$src" "$dst"
