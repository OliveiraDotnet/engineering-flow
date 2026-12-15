#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd -P)"
root="$(mktemp -d "${TMPDIR:-/tmp}/sg-mode.XXXXXXXX")"
trap 'case "$root" in "${TMPDIR:-/tmp}"/sg-mode.????????) rm -rf -- "$root";; esac' EXIT
pack_files=(.agents/tools/verify-envelope.ps1 docs/ai/project-map.md docs/engineering-flow/workflow.md prompts/13-tester-harness.md)
runtime_files=(.agent-pack/.runtime/task.lock .agent-pack/evidencias/test.log .ai-memory.toml)

fail() { echo "FAIL: $*" >&2; exit 1; }
assert_ignored() {
  local file="$1" expected="$2" rc=0
  git -C "$repo" check-ignore -q --no-index -- "$file" || rc=$?
  [ "$rc" -eq "$expected" ] || fail "check-ignore $file in $repo expected $expected, got $rc"
}

for mode in local versioned; do
  repo="$root/$mode"
  git init -q -b main "$repo"
  bash "$scripts/install-agent-pack.sh" "$repo" --profile core --pack-mode "$mode" >/dev/null
  if [ "$mode" = local ]; then
    expected=0
    [ ! -e "$repo/.agent-pack/state.txt" ] || fail 'Local installation created state'
  else
    expected=1
    [ -f "$repo/.agent-pack/state.txt" ] || fail 'Versioned installation missing state'
  fi
  [ -f "$repo/AGENTS.md" ] || fail 'Missing AGENTS.md'
  for f in "${pack_files[@]}"; do
    [ -f "$repo/$f" ] || fail "Missing $f"
    assert_ignored "$f" "$expected"
  done
  for f in "${runtime_files[@]}"; do assert_ignored "$f" 0; done
  assert_ignored AGENTS.md 1
  assert_ignored .agent-pack/state.txt "$expected"
  echo "PASS install $mode"
done

# Simulate an existing tracked pack with custom rules, CRLF and no trailing newline.
repo="$root/versioned"
printf '%s\r\n' '# Project rules' 'local-only/' '*.agent-pack.new' '*.agent-pack.backup-*' \
  '.agent-pack/*' '!.agent-pack/state.txt' '.ai-memory.toml' '.engineering-flow-evidence/' \
  '.grok/' '.claude/' 'Planejamento/' > "$repo/.gitignore"
printf 'planejamento/' >> "$repo/.gitignore"
printf '\nProject-owned guidance.\n' >> "$repo/AGENTS.md"
git -C "$repo" add -- .gitignore AGENTS.md .agent-pack/state.txt .agents docs/ai docs/engineering-flow prompts
cp "$repo/.gitignore" "$root/ignore"
cp "$repo/AGENTS.md" "$root/agents"
index="$(git -C "$repo" write-tree)"
resolver=(bash "$scripts/protect-engineering-flow-files.sh" "$repo" resolve-mode)
[ "$("${resolver[@]}" </dev/null)" = versioned ] || fail 'Tracked pack not detected'
if command -v script >/dev/null && script --version 2>/dev/null | grep -qi util-linux; then
  export SG_TEST_SCRIPTS="$scripts" SG_TEST_ROOT="$root"
  printf '1\n' | script -qec 'bash "$SG_TEST_SCRIPTS/protect-engineering-flow-files.sh" "$SG_TEST_ROOT/local" resolve-mode' /dev/null > "$root/prompt"
  grep -Fq "$root/local" "$root/prompt" || fail 'Prompt missing target path'
  grep -Eq 'versioned[[:space:]]*$' "$root/prompt" || fail 'Interactive choice ignored'
  echo 'PASS interactive selection'
fi
update=(bash "$scripts/update-agent-pack.sh" "$repo" --apply --keep-local guidance.agents)
"${update[@]}" --pack-mode versioned >/dev/null
cmp "$repo/.gitignore" "$root/ignore"
cmp "$repo/AGENTS.md" "$root/agents"
echo 'PASS update preserves project policy byte-for-byte'

cp "$repo/.agent-pack/state.txt" "$root/state"
if "${update[@]}" --pack-mode local >/dev/null 2>&1; then fail 'Local mode accepted for tracked pack'; fi
cmp "$repo/.agent-pack/state.txt" "$root/state"
cmp "$repo/.gitignore" "$root/ignore"
cmp "$repo/AGENTS.md" "$root/agents"
[ "$index" = "$(git -C "$repo" write-tree)" ] || fail 'Index changed'
echo 'PASS local mode refused for tracked pack'
