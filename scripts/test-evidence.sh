#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
harness="$root/repo-template/.agents/skills/harness-cycle/scripts"
temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
repo="$temp/repo"
runtime="$repo/.agent-pack/.runtime"
status="$runtime/test-status.json"

assert_evidence() {
  local scenario="$1" verify_code="$2" commit_code="$3" result rc=0
  result="$(bash "$root/tools/verify-envelope.sh" --repo "$repo" 2>&1)" || rc=$?
  if [ "$rc" -ne "$verify_code" ]; then
    echo "$scenario verifier expected $verify_code, got $rc ($result)" >&2
    exit 1
  fi
  rc=0
  result="$(bash "$harness/run-implementor.sh" --repo "$repo" --card-id AB-601 \
    --commit-gate2 --paths value.txt --commit-message 'AB-601 validation' 2>&1)" || rc=$?
  if [ "$rc" -ne "$commit_code" ]; then
    echo "$scenario commit expected $commit_code, got $rc ($result)" >&2
    exit 1
  fi
  local committed=0
  if [ "$(git -C "$repo" rev-parse HEAD)" != "$original_head" ]; then committed=1; fi
  if (( (commit_code == 0) != committed )); then
    echo "$scenario unexpected HEAD" >&2
    exit 1
  fi
  echo "PASS $scenario"
}

git init -q -b feat/AB-601 "$repo"
git -C "$repo" config user.name Test
git -C "$repo" config user.email test@example.com
git -C "$repo" config commit.gpgsign false
printf '.agent-pack/\n' > "$repo/.gitignore"
printf old > "$repo/value.txt"
printf content > "$repo/remove.txt"
git -C "$repo" add .
git -C "$repo" commit -q -m fixture
original_head="$(git -C "$repo" rev-parse HEAD)"
mkdir -p "$runtime"
printf '%s\n' '{"card":"AB-601"}' > "$runtime/session-state.json"
printf '%s\n' '<!-- ef:paths:begin -->' value.txt extra.txt remove.txt '<!-- ef:paths:end -->' > "$runtime/TASK_SPEC.md"
printf ok > "$repo/value.txt"
bash "$harness/run-tester.sh" --repo "$repo" --card-id AB-601 --phase validate --test-cmd "grep -Fxq ok value.txt"
cp "$status" "$temp/good.json"
for field in cardId secretScan; do
  python3 -c 'import json, sys; data = json.load(sys.stdin); del data[sys.argv[1]]; print(json.dumps(data))' "$field" < "$temp/good.json" > "$status"
  if [ "$field" = cardId ]; then assert_evidence 'missing cardId' 14 4
  else assert_evidence 'missing secretScan' 13 4; fi
done
cp "$temp/good.json" "$status"
printf broken > "$repo/value.txt"
assert_evidence 'stale tracked file' 14 4
printf ok > "$repo/value.txt"
printf new > "$repo/extra.txt"
assert_evidence 'new untracked file' 14 4
rm "$repo/extra.txt" "$repo/remove.txt"
assert_evidence 'deleted tracked file' 14 4
printf content > "$repo/remove.txt"
assert_evidence 'valid tested content' 0 0

git -C "$repo" mv -- value.txt extra.txt
bash "$harness/run-tester.sh" --repo "$repo" --card-id AB-601 --test-cmd 'test -f extra.txt'
bash "$harness/run-implementor.sh" --repo "$repo" --card-id AB-601 --commit-gate2 \
  --paths value.txt,extra.txt --commit-message 'Authorized rename'
[ -z "$(git -C "$repo" status --porcelain)" ]
echo 'PASS authorized rename commit'
