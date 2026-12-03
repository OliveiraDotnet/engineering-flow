#!/usr/bin/env bash
# Circuit breaker tests (SpecGuard 6.3.0): cases D-01 .. D-12 plus gate registration.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PACK_ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
TOOLS="$PACK_ROOT/repo-template/.agents/tools"
SESSION="$TOOLS/session-state.sh"
VERIFY="$TOOLS/verify-envelope.sh"
HARNESS_DIR="$PACK_ROOT/repo-template/.agents/skills/harness-cycle/scripts"
SUPERVISOR="$HARNESS_DIR/supervise-harness.sh"
TESTER="$HARNESS_DIR/run-tester.sh"
TEMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/ef-breakers.XXXXXX")"
trap 'case "$TEMP_ROOT" in "${TMPDIR:-/tmp}"/ef-breakers.*) rm -rf -- "$TEMP_ROOT" ;; esac' EXIT

passed=0
fail() { echo "FALHOU: $*" >&2; exit 1; }
pass() { passed=$((passed + 1)); echo "PASSOU: $*"; }

mkrepo() { # mkrepo <dir> <branch> <card>
  local r="$1" b="$2" card="$3"
  mkdir -p "$r"
  git -C "$r" init -q -b main
  git -C "$r" config user.email ci@example.com
  git -C "$r" config user.name CI
  printf '.agent-pack/\n' > "$r/.gitignore"
  printf '0\n' > "$r/value.txt"
  git -C "$r" add -A && git -C "$r" commit -q -m initial
  git -C "$r" checkout -q -b "$b"
  mkdir -p "$r/.agent-pack/.runtime"
  bash "$SESSION" init --card "$card" --tier 2 --repo "$r" >/dev/null
}
write_spec() { # write_spec <repo> [budget block text]
  { printf '# Spec\n\n<!-- ef:paths:begin -->\n- value.txt\n<!-- ef:paths:end -->\n'
    [ -z "${2:-}" ] || printf '\n<!-- ef:budget:begin -->\n%s\n<!-- ef:budget:end -->\n' "$2"
  } > "$1/.agent-pack/.runtime/TASK_SPEC.md"
}
write_status() { printf '{"cardId":"%s","passed":true,"secretScan":{"status":"clean"}}\n' "$2" > "$1/.agent-pack/.runtime/test-status.json"; }
json() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))" "$1" "$2"; }

# D-01: delegate creates nodes with the right depth (TL=0, Impl=1, Tester=2)
R1="$TEMP_ROOT/d01"; mkrepo "$R1" feat/AB-1-x AB-1
bash "$SESSION" delegate --parent root --role Implementor --repo "$R1" >/dev/null
bash "$SESSION" delegate --parent d1 --role Tester --repo "$R1" >/dev/null
bash "$SESSION" delegate --parent d2 --role sub-tester --repo "$R1" >/dev/null
[ "$(json "$R1/.agent-pack/.runtime/session-state.json" "[d['depth'] for d in d['delegations']]")" = "[1, 2, 3]" ] || fail "D-01 depths"
pass "D-01 delegate cria nos com depth 1,2,3"

# D-02: 4th level exits 15, status DEPTH_EXCEEDED, node not created
rc=0; bash "$SESSION" delegate --parent d3 --role too-deep --repo "$R1" >/dev/null 2>"$TEMP_ROOT/e02" || rc=$?
[ "$rc" -eq 15 ] || fail "D-02 expected exit 15, got $rc"
grep -q DEPTH_EXCEEDED "$TEMP_ROOT/e02" || fail "D-02 stderr"
[ "$(json "$R1/.agent-pack/.runtime/session-state.json" "len(d['delegations'])")" = "3" ] || fail "D-02 node was created"
[ "$(json "$R1/.agent-pack/.runtime/session-state.json" "d['status']")" = "DEPTH_EXCEEDED" ] || fail "D-02 status"
pass "D-02 quarto nivel: exit 15, status DEPTH_EXCEEDED, no nao criado"

# D-03: custom max_depth=2 respected; 6 refused without decision_ref
R3="$TEMP_ROOT/d03"; mkrepo "$R3" feat/AB-3-x AB-3
write_spec "$R3" $'max_depth: 2\nmax_tokens_per_cycle: 1000\nmax_children_per_node: 3'
bash "$SESSION" delegate --parent root --role Implementor --repo "$R3" >/dev/null
bash "$SESSION" delegate --parent d1 --role Tester --repo "$R3" >/dev/null
rc=0; bash "$SESSION" delegate --parent d2 --role x --repo "$R3" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 15 ] || fail "D-03 max_depth=2 not respected (rc=$rc)"
write_spec "$R3" $'max_depth: 6'
rc=0; bash "$SESSION" delegate --parent root --role y --repo "$R3" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] || fail "D-03 max_depth=6 should be refused (rc=$rc)"
rc=0; bash "$SESSION" update --max-depth 6 --repo "$R3" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] || fail "D-03 --max-depth 6 should be refused (rc=$rc)"
pass "D-03 max_depth=2 respeitado (exit 15); 6 recusado (exit 2) sem decisao"

# D-04: spend accumulates per node and total
R4="$TEMP_ROOT/d04"; mkrepo "$R4" feat/AB-4-x AB-4
write_spec "$R4" $'max_depth: 3\nmax_tokens_per_cycle: 100000'
bash "$SESSION" delegate --parent root --role Implementor --repo "$R4" >/dev/null
bash "$SESSION" delegate --parent d1 --role Tester --repo "$R4" >/dev/null
bash "$SESSION" spend --delegation d1 --tokens-in 100 --tokens-out 50 --repo "$R4" >/dev/null
bash "$SESSION" spend --delegation d1 --tokens-in 10 --tokens-out 5 --repo "$R4" >/dev/null
bash "$SESSION" spend --delegation d2 --tokens-in 20 --tokens-out 15 --source estimated --repo "$R4" >/dev/null
S4="$R4/.agent-pack/.runtime/session-state.json"
[ "$(json "$S4" "(d['delegations'][0]['tokensIn'], d['delegations'][0]['tokensOut'], d['tokensUsed'])")" = "(110, 55, 200)" ] || fail "D-04 totals"
pass "D-04 spend acumula por no (110/55) e total (200)"

# D-05: exceeding the budget exits 16 and sets BUDGET_EXCEEDED
R5="$TEMP_ROOT/d05"; mkrepo "$R5" feat/AB-5-x AB-5
write_spec "$R5" $'max_depth: 3\nmax_tokens_per_cycle: 300'
bash "$SESSION" delegate --parent root --role Implementor --repo "$R5" >/dev/null
bash "$SESSION" spend --delegation d1 --tokens-in 100 --tokens-out 100 --repo "$R5" >/dev/null
rc=0; bash "$SESSION" spend --delegation d1 --tokens-in 100 --tokens-out 1 --repo "$R5" >/dev/null 2>"$TEMP_ROOT/e05" || rc=$?
[ "$rc" -eq 16 ] || fail "D-05 expected 16, got $rc"
grep -q BUDGET_EXCEEDED "$TEMP_ROOT/e05" || fail "D-05 stderr"
[ "$(json "$R5/.agent-pack/.runtime/session-state.json" "d['status']")" = "BUDGET_EXCEEDED" ] || fail "D-05 status"
pass "D-05 estouro de tokens: exit 16, BUDGET_EXCEEDED"

# D-06: verify-envelope returns 15 / 16 with ENVELOPE_VIOLATION [15|16]
write_status "$R1" AB-1; write_spec "$R1"
rc=0; bash "$VERIFY" --repo "$R1" >/dev/null 2>"$TEMP_ROOT/e06a" || rc=$?
[ "$rc" -eq 15 ] || fail "D-06 expected 15, got $rc"; grep -q 'ENVELOPE_VIOLATION \[15\]' "$TEMP_ROOT/e06a" || fail "D-06 message 15"
write_status "$R5" AB-5; write_spec "$R5" $'max_depth: 3\nmax_tokens_per_cycle: 300'
rc=0; bash "$VERIFY" --repo "$R5" >/dev/null 2>"$TEMP_ROOT/e06b" || rc=$?
[ "$rc" -eq 16 ] || fail "D-06 expected 16, got $rc"; grep -q 'ENVELOPE_VIOLATION \[16\]' "$TEMP_ROOT/e06b" || fail "D-06 message 16"
pass "D-06 verify-envelope: exit 15 e 16 com mensagem ENVELOPE_VIOLATION"

# D-07: 10/11/12/13/14 unchanged; ENVELOPE_OK shows depth/tokens
R7="$TEMP_ROOT/d07"; mkrepo "$R7" feat/AB-7-x AB-7; write_spec "$R7"; write_status "$R7" AB-7
out="$(bash "$VERIFY" --repo "$R7" 2>&1)"
echo "$out" | grep -q 'ENVELOPE_OK:.*depth_max=0/3 | tokens=0/UNMETERED' || fail "D-07 ENVELOPE_OK format: $out"
git -C "$R7" checkout -q main
rc=0; bash "$VERIFY" --repo "$R7" >/dev/null 2>&1 || rc=$?; [ "$rc" -eq 10 ] || fail "D-07 expected 10, got $rc"
git -C "$R7" checkout -q feat/AB-7-x
printf 'x\n' > "$R7/src-extra.txt"
rc=0; bash "$VERIFY" --repo "$R7" >/dev/null 2>&1 || rc=$?; [ "$rc" -eq 11 ] || fail "D-07 expected 11, got $rc"
rm -f "$R7/src-extra.txt"
printf '{"cardId":"AB-7","passed":false,"reason":"SECRET_IN_LOG","secretScan":{"status":"findings"}}\n' > "$R7/.agent-pack/.runtime/test-status.json"
rc=0; bash "$VERIFY" --repo "$R7" >/dev/null 2>&1 || rc=$?; [ "$rc" -eq 13 ] || fail "D-07 expected 13, got $rc"
write_status "$R7" AB-OTHER
rc=0; bash "$VERIFY" --repo "$R7" >/dev/null 2>&1 || rc=$?; [ "$rc" -eq 14 ] || fail "D-07 expected 14, got $rc"
git -C "$R7" add -f .agent-pack/.runtime/TASK_SPEC.md
rc=0; bash "$VERIFY" --repo "$R7" >/dev/null 2>&1 || rc=$?; [ "$rc" -eq 12 ] || fail "D-07 expected 12, got $rc"
pass "D-07 exits 10, 11, 12, 13, 14 intactos e ENVELOPE_OK com depth_max/tokens"

# D-08: 6.2.0 state (no new fields) and no ef:budget: depth 3 enforced, tokens UNMETERED, no failure
R8="$TEMP_ROOT/d08"; mkrepo "$R8" feat/AB-8-x AB-8; write_spec "$R8"; write_status "$R8" AB-8
cat > "$R8/.agent-pack/.runtime/session-state.json" <<'JSON'
{"schemaVersion":"6.0","card":"AB-8","tier":1,"branch":"feat/AB-8-x","phase":"triagem","activeRole":"Tech Lead","headCommit":"none","attempt":0,"criteria":[],"decisionsInScope":[],"deadEnds":[],"filesTouched":[],"blockedDecisions":0,"envelopeViolations":0,"nextAction":"","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:00:00Z"}
JSON
bash "$SESSION" show --repo "$R8" >/dev/null || fail "D-08 show on 6.2.0 state"
bash "$SESSION" delegate --parent root --role Implementor --repo "$R8" >/dev/null || fail "D-08 delegate on 6.2.0 state"
rc=0; bash "$VERIFY" --repo "$R8" >"$TEMP_ROOT/o08" 2>"$TEMP_ROOT/e08" || rc=$?
[ "$rc" -eq 0 ] || fail "D-08 expected 0, got $rc"
grep -q 'UNMETERED' "$TEMP_ROOT/e08" || fail "D-08 missing UNMETERED warning"
grep -q 'depth_max=1/3 | tokens=0/UNMETERED' "$TEMP_ROOT/o08" || fail "D-08 summary"
pass "D-08 estado 6.2.0 sem ef:budget: exit 0 + aviso UNMETERED"

# D-09: supervisor stops on 15/16 without consuming an attempt or UNABLE_TO_VALIDATE
R9="$TEMP_ROOT/d09"; mkrepo "$R9" feat/AB-9-x AB-9
bash "$SESSION" delegate --parent root --role a --repo "$R9" >/dev/null
bash "$SESSION" delegate --parent d1 --role b --repo "$R9" >/dev/null
bash "$SESSION" delegate --parent d2 --role c --repo "$R9" >/dev/null
bash "$SESSION" delegate --parent d3 --role d --repo "$R9" >/dev/null 2>&1 || true
rc=0
bash "$SUPERVISOR" --repo "$R9" --card-id AB-9 --demand-type Feature \
  --implementor-cmd "touch implementor-ran.marker" --test-cmd "true" >"$TEMP_ROOT/o09" 2>"$TEMP_ROOT/e09" || rc=$?
[ "$rc" -eq 15 ] || fail "D-09 expected 15, got $rc"
grep -q 'DEPTH_EXCEEDED' "$TEMP_ROOT/e09" || fail "D-09 stderr"
! grep -q 'UNABLE_TO_VALIDATE' "$TEMP_ROOT/e09" || fail "D-09 must not be UNABLE_TO_VALIDATE"
! grep -q 'Tentativa' "$TEMP_ROOT/o09" || fail "D-09 consumed an attempt"
[ ! -e "$R9/implementor-ran.marker" ] || fail "D-09 implementor ran"
[ "$(json "$R9/.agent-pack/.runtime/test-status.json" "(d['passed'], d['reason'])")" = "(False, 'DEPTH_EXCEEDED')" ] || fail "D-09 test-status"
# budget path: implementor reports usage via stream-json style lines
R9B="$TEMP_ROOT/d09b"; mkrepo "$R9B" feat/AB-90-x AB-90
write_spec "$R9B" $'max_depth: 3\nmax_tokens_per_cycle: 1000'
bash "$SESSION" delegate --parent root --role Implementor --repo "$R9B" >/dev/null
rc=0
EF_DELEGATION_ID=d1 bash "$SUPERVISOR" --repo "$R9B" --card-id AB-90 --demand-type Feature \
  --implementor-cmd "echo '{\"usage\":{\"input_tokens\":600,\"output_tokens\":500}}'" --test-cmd "true" >"$TEMP_ROOT/o09b" 2>"$TEMP_ROOT/e09b" || rc=$?
[ "$rc" -eq 16 ] || fail "D-09 budget expected 16, got $rc"
grep -q BUDGET_EXCEEDED "$TEMP_ROOT/e09b" || fail "D-09 budget stderr"
[ "$(json "$R9B/.agent-pack/.runtime/test-status.json" "d['reason']")" = "BUDGET_EXCEEDED" ] || fail "D-09 budget reason"
[ "$(json "$R9B/.agent-pack/.runtime/session-state.json" "(d['tokensUsed'], d['tokenSource'])")" = "(1100, 'reported')" ] || fail "D-09 reported tokens"
pass "D-09 supervisor para em 15 e 16, sem consumir tentativa; reason em test-status.json; tokens reported"

# D-10: 3-attempt limit intact (UNABLE_TO_VALIDATE, exit 1) with breakers configured but not breached
R10="$TEMP_ROOT/d10"; mkrepo "$R10" feat/AB-10-x AB-10
write_spec "$R10" $'max_depth: 3\nmax_tokens_per_cycle: 100000'
rc=0
bash "$SUPERVISOR" --repo "$R10" --card-id AB-10 --demand-type Feature \
  --implementor-cmd "printf broken > value.txt" --test-cmd "false" --max-retries 3 >"$TEMP_ROOT/o10" 2>"$TEMP_ROOT/e10" || rc=$?
[ "$rc" -eq 1 ] || fail "D-10 expected 1, got $rc"
grep -q UNABLE_TO_VALIDATE "$TEMP_ROOT/e10" || fail "D-10 stderr"
[ "$(grep -c 'Tentativa' "$TEMP_ROOT/o10")" -eq 3 ] || fail "D-10 attempts"
pass "D-10 limite de 3 tentativas intacto (UNABLE_TO_VALIDATE, exit 1)"

# D-11: evidence records delegations and budget (numbers only)
R11="$TEMP_ROOT/d11"; mkrepo "$R11" fix/AB-11-x AB-11
write_spec "$R11" $'max_depth: 3\nmax_tokens_per_cycle: 5000'
bash "$SESSION" delegate --parent root --role Implementor --harness agy --repo "$R11" >/dev/null
bash "$SESSION" spend --delegation d1 --tokens-in 120 --tokens-out 80 --repo "$R11" >/dev/null
bash "$TESTER" --repo "$R11" --card-id AB-11 --demand-type Feature --phase validate --test-cmd "true" >/dev/null
EV="$R11/.agent-pack/evidencias/AB-11/EVIDENCIA.md"
grep -q 'Delegações e Orçamento' "$EV" || fail "D-11 section missing"
grep -q 'Tokens: 200/5000 (reported)' "$EV" || fail "D-11 totals"
grep -q 'd1 <- root | Implementor | depth=1 | in=120 out=80' "$EV" || fail "D-11 node line"
pass "D-11 EVIDENCIA.md traz 'Delegações e Orçamento' (so numeros)"

# D-12: close writes max_depth_reached, tokens_total, breaker to metrics.jsonl
bash "$SESSION" close --repo "$R5" >/dev/null
line="$(tail -n 1 "$R5/.agent-pack/.runtime/metrics.jsonl")"
echo "$line" | grep -q '"max_depth_reached":1' || fail "D-12 depth: $line"
echo "$line" | grep -q '"tokens_total":301' || fail "D-12 tokens: $line"
echo "$line" | grep -q '"breaker":"BUDGET_EXCEEDED"' || fail "D-12 breaker: $line"
pass "D-12 close grava max_depth_reached, tokens_total, breaker"

# G-01: gate registration
RG="$TEMP_ROOT/g01"; mkrepo "$RG" feat/AB-20-x AB-20
rc=0; bash "$SESSION" update --gate gate1 --repo "$RG" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] || fail "G-01 --gate without --approved-by should exit 2 (rc=$rc)"
bash "$SESSION" update --gate gate1 --approved-by "Aprovador Teste" --repo "$RG" >/dev/null
bash "$SESSION" update --gate gate2 --approved-by "Aprovador Teste" --repo "$RG" >/dev/null
[ "$(json "$RG/.agent-pack/.runtime/session-state.json" "(d['gates']['gate1']['approvedBy'], 'approvedAt' in d['gates']['gate2'], 'head' in d['gates']['gate2'])")" = "('Aprovador Teste', True, True)" ] || fail "G-01 gates"
bash "$SESSION" show --repo "$RG" | grep -q 'Gates: gate1=Aprovador Teste, gate2=Aprovador Teste' || fail "G-01 show"
pass "G-01 gates gravados com approvedBy/approvedAt/head; --gate exige --approved-by"

echo "test-circuit-breakers: passou=$passed falhou=0"
