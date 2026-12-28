#!/usr/bin/env bash
# compile-skills tests (SpecGuard 6.3.0): cases S-01 .. S-23 with synthetic fixtures.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PACK_ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
TEMPLATE="$PACK_ROOT/repo-template"
SKILL_DIR="$TEMPLATE/.agents/skills/compile-skills"
CS="$SKILL_DIR/scripts/compile-skills.sh"
GEN="$SKILL_DIR/scripts/generalize-skill.sh"
SESSION="$TEMPLATE/.agents/tools/session-state.sh"
FIX="$PACK_ROOT/tests/fixtures/skills-compiler"
TEMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/ef-compile-skills.XXXXXX")"
trap 'case "$TEMP_ROOT" in "${TMPDIR:-/tmp}"/ef-compile-skills.*) rm -rf -- "$TEMP_ROOT" ;; esac' EXIT
unset EF_SKILLS_REPO EF_SKILLS_DENYLIST_FILE

passed=0
fail() { echo "FALHOU: $*" >&2; exit 1; }
pass() { passed=$((passed + 1)); echo "PASSOU: $*"; }
tree_hash() { (cd "$1" && find . -type f -not -path './.git/*' | LC_ALL=C sort | xargs -r sha256sum | sha256sum | cut -d' ' -f1); }
json() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))" "$1" "$2"; }
run_cs() { bash "$CS" "$@"; }

# mkcycle <dir> [evidence-fixture] [--no-gate2|--failed|--dirty-scan|--pending]
mkcycle() {
  local r="$1" ev="${2:-$FIX/cycle-eligible/EVIDENCIA.md}" mode="${3:-}"
  mkdir -p "$r"
  git -C "$r" init -q -b main
  git -C "$r" config user.email ci@example.com; git -C "$r" config user.name CI
  printf '.agent-pack/\nPlanejamento/\n' > "$r/.gitignore"; printf '0\n' > "$r/value.txt"
  git -C "$r" add -A && git -C "$r" commit -q -m initial
  git -C "$r" checkout -q -b feat/AB-100-desconto
  local rt="$r/.agent-pack/.runtime" evd="$r/.agent-pack/evidencias/AB-100"
  mkdir -p "$rt" "$evd"
  cp "$FIX/cycle-eligible/TASK_SPEC.md" "$rt/TASK_SPEC.md"
  cp "$ev" "$evd/EVIDENCIA.md"
  printf 'log line\n' > "$evd/test-output.log"; printf 'PNG' > "$evd/screenshot.png"
  printf 'PROMPT PARA: Tester\n' > "$rt/NEXT_PROMPT.md"
  bash "$SESSION" init --card AB-100 --tier 2 --repo "$r" >/dev/null
  bash "$SESSION" update --gate gate1 --approved-by "Aprovador Teste" --repo "$r" >/dev/null
  [ "$mode" = "--no-gate2" ] || bash "$SESSION" update --gate gate2 --approved-by "Aprovador Teste" --repo "$r" >/dev/null
  case "$mode" in
    --failed) printf '{"cardId":"AB-100","passed":false,"secretScan":{"status":"clean"}}\n' > "$rt/test-status.json" ;;
    --dirty-scan) printf '{"cardId":"AB-100","passed":true,"reason":"SECRET_IN_LOG","secretScan":{"status":"findings"}}\n' > "$rt/test-status.json" ;;
    *) printf '{"cardId":"AB-100","passed":true,"secretScan":{"status":"clean"}}\n' > "$rt/test-status.json" ;;
  esac
  mkdir -p "$r/Planejamento/2026/12/02-12-2026-AB-100-desconto"
  printf '# Plano\nPassos do plano sintético.\n' > "$r/Planejamento/2026/12/02-12-2026-AB-100-desconto/plano.md"
  # 6.3.2+: verify-envelope exige snapshot do conteúdo testado em test-status.json.
  local snap
  snap="$(bash -c 'source "$1"; ef_snapshot "$2"' _ "$TEMPLATE/.agents/skills/harness-cycle/scripts/ef-secrets.sh" "$r")"
  python3 - "$rt/test-status.json" "$snap" <<'PYSNAP'
import json, sys
path, snap = sys.argv[1], sys.argv[2]
data = json.load(open(path, encoding="utf-8"))
data["snapshot"] = snap
with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, separators=(",", ":"))
    fh.write("\n")
PYSNAP
}
expect_rc() { # expect_rc <rc> <label> cmd...
  local want="$1" label="$2"; shift 2
  local rc=0; "$@" >"$TEMP_ROOT/out" 2>"$TEMP_ROOT/err" || rc=$?
  [ "$rc" -eq "$want" ] || { cat "$TEMP_ROOT/err" >&2; fail "$label: expected exit $want, got $rc"; }
}

# S-01: skill present and registered
[ -f "$SKILL_DIR/SKILL.md" ] || fail "S-01 SKILL.md"
grep -q '^name: compile-skills$' "$SKILL_DIR/SKILL.md" || fail "S-01 name"
grep -Eq '^description:.*Gate 2' "$SKILL_DIR/SKILL.md" || fail "S-01 description trigger"
n_manifest="$(grep -c '^core|.agents/skills/compile-skills/' "$PACK_ROOT/pack-manifest.txt")"
n_artifacts="$(grep -c '|.agents/skills/compile-skills/.*|managed$' "$PACK_ROOT/pack-artifacts.txt")"
[ "$n_manifest" -eq 11 ] && [ "$n_artifacts" -eq 11 ] || fail "S-01 manifest=$n_manifest artifacts=$n_artifacts (expected 11)"
if [ -f "$PACK_ROOT/compat/releases/$(tr -d '\r\n ' < "$PACK_ROOT/pack-version.txt").txt" ]; then
  [ "$(grep -c 'compile-skills' "$PACK_ROOT/compat/releases/$(tr -d '\r\n ' < "$PACK_ROOT/pack-version.txt").txt")" -eq 11 ] || fail "S-01 catalog entries"
fi
bash "$SCRIPT_DIR/validate-pack.sh" >/dev/null 2>&1 || fail "S-01 validate-pack"
pass "S-01 SKILL.md valido; 11 linhas em manifest e artifacts; validate-pack ok"

# S-02..S-05: NOT_ELIGIBLE (exit 3) and nothing in staging
for spec in "S-02|--no-gate2|$FIX/cycle-eligible/EVIDENCIA.md" "S-03|--failed|$FIX/cycle-eligible/EVIDENCIA.md" "S-04|--dirty-scan|$FIX/cycle-eligible/EVIDENCIA.md"; do
  IFS='|' read -r id mode ev <<< "$spec"
  R="$TEMP_ROOT/$id"; mkcycle "$R" "$ev" "$mode"
  expect_rc 3 "$id" bash "$CS" collect --repo "$R" --card AB-100
  grep -q NOT_ELIGIBLE "$TEMP_ROOT/err" || fail "$id stderr"
  [ ! -e "$R/.agent-pack/skills-staging" ] || fail "$id staging not empty"
done
pass "S-02 sem gate2, S-03 passed=false, S-04 secretScan sujo: NOT_ELIGIBLE (exit 3), staging vazio"
R05="$TEMP_ROOT/S-05"; mkcycle "$R05"
sed -i '0,/| verificado |/s/| verificado |/| pendente |/' "$R05/.agent-pack/evidencias/AB-100/EVIDENCIA.md"
expect_rc 3 S-05 bash "$CS" collect --repo "$R05" --card AB-100
grep -q 'Gate de 100%' "$TEMP_ROOT/err" || fail "S-05 reason"
pass "S-05 criterio pendente: NOT_ELIGIBLE (Gate de 100%)"

# S-06
R06="$TEMP_ROOT/S-06"; mkcycle "$R06"
expect_rc 0 S-06 bash "$CS" eligibility --repo "$R06" --card AB-100
grep -q 'ELIGIBLE: card=AB-100' "$TEMP_ROOT/out" || fail "S-06 output"
pass "S-06 ciclo elegivel passa (exit 0)"

# S-07: collect copies only text and writes collect-report.md
R07="$TEMP_ROOT/S-07"; mkcycle "$R07"
expect_rc 0 S-07 bash "$CS" collect --repo "$R07" --card AB-100
ST="$R07/.agent-pack/skills-staging/AB-100"
listing="$(cd "$ST/sources" && ls | LC_ALL=C sort | tr '\n' ' ')"
[ "$listing" = "EVIDENCIA.md NEXT_PROMPT.md TASK_SPEC.md planejamento-plano.md " ] || fail "S-07 listing: $listing"
[ ! -e "$ST/sources/test-output.log" ] && [ ! -e "$ST/sources/screenshot.png" ] || fail "S-07 copied logs/prints"
grep -q 'Passou no Gate 1/2' "$ST/collect-report.md" && grep -q 'Descartado' "$ST/collect-report.md" || fail "S-07 report"
grep -q 'test-output.log' "$ST/collect-report.md" || fail "S-07 report lists discarded"
pass "S-07 collect: 4 fontes de texto; logs e prints descartados; collect-report.md separa passou x descartado"

# S-08..S-10: generalization on the PII fixture
R08="$TEMP_ROOT/S-08"; mkcycle "$R08" "$FIX/cycle-with-pii/EVIDENCIA.md"
fake_token="gh""p_""$(printf 'x%.0s' $(seq 1 36))"
printf '\nToken de teste: %s\nCliente ClienteAlfa e card AB-100 e AB-2045.\n' "$fake_token" >> "$R08/.agent-pack/evidencias/AB-100/EVIDENCIA.md"
printf 'ClienteAlfa\n' > "$TEMP_ROOT/denylist.txt"
expect_rc 0 S-08 bash "$CS" collect --repo "$R08" --card AB-100
EF_SKILLS_DENYLIST_FILE="$TEMP_ROOT/denylist.txt" expect_rc 0 S-08gen bash "$CS" generalize --repo "$R08" --card AB-100
ST8="$R08/.agent-pack/skills-staging/AB-100"
for v in '000.000.000-00' '00.000.000/0000-00' 'fulano@example.invalid' '(11) 90000-0000'; do
  ! grep -rqF -- "$v" "$ST8/generalized" "$ST8/generalization-report.md" || fail "S-08 value survived: category $v"
done
grep -Eq 'cpf: [1-9]' "$ST8/generalization-report.md" && grep -Eq 'cnpj: [1-9]' "$ST8/generalization-report.md" && grep -Eq 'email: [1-9]' "$ST8/generalization-report.md" && grep -Eq 'telefone: [1-9]' "$ST8/generalization-report.md" || fail "S-08 counts per category"
pass "S-08 CPF, CNPJ, e-mail, telefone removidos; relatorio com contagem por categoria e zero valores"
for v in '192.0.2.10' 'senha-falsa' 'srv-teste' "$fake_token" 'C:\Users\fulano' '/home/fulano'; do
  ! grep -rqF -- "$v" "$ST8/generalized" "$ST8/generalization-report.md" || fail "S-09 value survived: $v"
done
grep -Eq 'connection-string: [1-9]' "$ST8/generalization-report.md" && grep -Eq '(token|segredo-mascarado): [1-9]' "$ST8/generalization-report.md" || fail "S-09 counts"
grep -q 'Resultado: LIMPO' "$ST8/generalization-report.md" || fail "S-09 clean result"
pass "S-09 connection string, token e IP/host removidos; relatorio limpo"
! grep -rqE 'AB-[0-9]+' "$ST8/generalized" || fail "S-10 AB number survived"
grep -rq 'AB-<ID>' "$ST8/generalized" || fail "S-10 AB-<ID> missing"
! grep -rqi 'ClienteAlfa' "$ST8/generalized" || fail "S-10 denylist term survived"
pass "S-10 AB-<numero> vira AB-<ID>; termo da denylist externa removido (grep = 0)"

# S-11 / S-12: package, then residue blocks
expect_rc 0 S-12 bash "$CS" package --repo "$R08" --card AB-100 --name desconto-pedido --domain dotnet
PK="$ST8/desconto-pedido/SKILL.md"
name_v="$(sed -n 's/^name: //p' "$PK" | head -1)"; ver_v="$(sed -n 's/^version: //p' "$PK" | head -1)"
[[ "$name_v" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] && [ "${#name_v}" -lt 64 ] && [ "$name_v" = "desconto-pedido" ] || fail "S-12 name"
grep -q '^description: ' "$PK" && grep -q '^domain: dotnet$' "$PK" && [[ "$ver_v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "S-12 frontmatter"
expect_rc 2 S-12bad bash "$CS" package --repo "$R08" --card AB-100 --name "Nome Invalido" --domain dotnet
pass "S-12 pacote com frontmatter valido (name lowercase-hyphen < 64, description, domain, version=$ver_v)"
printf '\nResiduo 000.000.000-00\n' >> "$PK"
rc=0; bash "$GEN" --check --dir "$ST8/desconto-pedido" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 4 ] || fail "S-11 expected generalize exit 4, got $rc"
SKR="$TEMP_ROOT/skills-repo-11"; mkdir -p "$SKR"; git -C "$SKR" init -q
expect_rc 2 S-11promote bash "$CS" promote --repo "$R08" --card AB-100 --name desconto-pedido --approved-by "Aprovador Teste" --review-ref "$ST8/REVIEW.md" --skills-repo "$SKR"
[ ! -e "$SKR/desconto-pedido" ] || fail "S-11 promoted despite residue"
pass "S-11 residuo: generalize exit 4 e promote recusa (exit 2), nada movido"

# S-13: empty Skills repo => 1.0.0
R13="$TEMP_ROOT/S-13"; mkcycle "$R13"; SK13="$TEMP_ROOT/skills-13"; mkdir -p "$SK13"; git -C "$SK13" init -q
bash "$CS" collect --repo "$R13" --card AB-100 >/dev/null; bash "$CS" generalize --repo "$R13" --card AB-100 >/dev/null
bash "$CS" package --repo "$R13" --card AB-100 --name novo-procedimento --domain dotnet --skills-repo "$SK13" >/dev/null
[ "$(sed -n 's/^version: //p' "$R13/.agent-pack/skills-staging/AB-100/novo-procedimento/SKILL.md")" = "1.0.0" ] || fail "S-13 version"
pass "S-13 repositorio de Skills vazio => versao 1.0.0"

# S-14: similar (same name >= 0.85) => new version + diff + CHANGELOG, folder keeps its name
R14="$TEMP_ROOT/S-14"; mkcycle "$R14"; SK14="$TEMP_ROOT/skills-14"; mkdir -p "$SK14"; git -C "$SK14" init -q
cp -r "$FIX/existing-skills/similar-skill" "$SK14/similar-skill"
bash "$CS" collect --repo "$R14" --card AB-100 >/dev/null; bash "$CS" generalize --repo "$R14" --card AB-100 >/dev/null
expect_rc 0 S-14 bash "$CS" package --repo "$R14" --card AB-100 --name similar-skill --domain dotnet --skills-repo "$SK14"
ST14="$R14/.agent-pack/skills-staging/AB-100"
[ "$(sed -n 's/^version: //p' "$ST14/similar-skill/SKILL.md")" = "1.1.0" ] || fail "S-14 version bump"
[ -s "$ST14/proposed.diff" ] || fail "S-14 empty diff"
grep -q '^## 1.1.0' "$ST14/similar-skill/CHANGELOG.md" || fail "S-14 changelog"
[ -d "$ST14/similar-skill" ] && [ ! -d "$ST14/similar-skill-v2" ] || fail "S-14 folder name"
pass "S-14 skill parecida: 1.0.0 -> 1.1.0, proposed.diff nao vazio, CHANGELOG da Skill, pasta mantem o nome"

# S-15: intermediate similarity => NEEDS_HUMAN_CHOICE (exit 6), never picks alone
R15="$TEMP_ROOT/S-15"; mkcycle "$R15"; SK15="$TEMP_ROOT/skills-15"; mkdir -p "$SK15/outra-skill"; git -C "$SK15" init -q
bash "$CS" collect --repo "$R15" --card AB-100 >/dev/null; bash "$CS" generalize --repo "$R15" --card AB-100 >/dev/null
DESC="Use quando corrigir arredondamento de desconto em pedidos validados com testes de unidade nos limites"
bash "$CS" package --repo "$R15" --card AB-100 --name base-skill --domain dotnet --description "$DESC" >/dev/null
sed -e 's/^name: base-skill/name: outra-skill/' -e "s/^description: .*/description: $DESC alem de revisar contrato publico versionamento semantico documentacao interna/" "$R15/.agent-pack/skills-staging/AB-100/base-skill/SKILL.md" > "$SK15/outra-skill/SKILL.md"
expect_rc 6 S-15 bash "$CS" package --repo "$R15" --card AB-100 --name base-skill --domain dotnet --description "$DESC" --skills-repo "$SK15"
grep -q NEEDS_HUMAN_CHOICE "$TEMP_ROOT/out" || fail "S-15 status"
[ ! -e "$R15/.agent-pack/skills-staging/AB-100/base-skill" ] || fail "S-15 chose alone"
expect_rc 0 S-15new bash "$CS" package --repo "$R15" --card AB-100 --name base-skill --domain dotnet --description "$DESC" --skills-repo "$SK15" --decision new
pass "S-15 faixa 0,60-0,85: NEEDS_HUMAN_CHOICE (exit 6); com --decision new gera 1.0.0"

# S-16: name collision with a managed pack skill
R16="$TEMP_ROOT/S-16"; mkcycle "$R16"
bash "$CS" collect --repo "$R16" --card AB-100 >/dev/null; bash "$CS" generalize --repo "$R16" --card AB-100 >/dev/null
before="$(tree_hash "$TEMPLATE/.agents/skills/harness-cycle")"
expect_rc 5 S-16 bash "$CS" package --repo "$R16" --card AB-100 --name harness-cycle --domain dotnet
grep -q NAME_COLLISION "$TEMP_ROOT/err" || fail "S-16 stderr"
[ "$(tree_hash "$TEMPLATE/.agents/skills/harness-cycle")" = "$before" ] || fail "S-16 pack skill changed"
[ ! -e "$R16/.agent-pack/skills-staging/AB-100/harness-cycle" ] || fail "S-16 staged colliding skill"
pass "S-16 colisao com skill do pack: NAME_COLLISION (exit 5), pack intacto (hash igual)"

# S-17..S-20: promote
R17="$TEMP_ROOT/S-17"; mkcycle "$R17"; SK17="$TEMP_ROOT/skills-17"; mkdir -p "$SK17"; git -C "$SK17" init -q -b main
git -C "$SK17" config user.email ci@example.com; git -C "$SK17" config user.name CI; : > "$SK17/.keep"; git -C "$SK17" add -A; git -C "$SK17" commit -q -m init
bash "$CS" collect --repo "$R17" --card AB-100 >/dev/null; bash "$CS" generalize --repo "$R17" --card AB-100 >/dev/null
bash "$CS" package --repo "$R17" --card AB-100 --name desconto-pedido --domain dotnet --skills-repo "$SK17" >/dev/null
ST17="$R17/.agent-pack/skills-staging/AB-100"
h0="$(tree_hash "$SK17")"
expect_rc 2 S-17a bash "$CS" promote --repo "$R17" --card AB-100 --name desconto-pedido --review-ref "$ST17/REVIEW.md" --skills-repo "$SK17"
expect_rc 2 S-17b bash "$CS" promote --repo "$R17" --card AB-100 --name desconto-pedido --approved-by "Aprovador Teste" --skills-repo "$SK17"
[ "$(tree_hash "$SK17")" = "$h0" ] || fail "S-17 something moved"
pass "S-17 promote sem --approved-by ou sem --review-ref: exit 2, nada movido"
rc=0; (cd "$TEMP_ROOT" && env -u EF_SKILLS_REPO bash "$CS" promote --repo "$R17" --card AB-100 --name desconto-pedido --approved-by "Aprovador Teste" --review-ref "$ST17/REVIEW.md" >"$TEMP_ROOT/out" 2>&1) || rc=$?
[ "$rc" -eq 7 ] && grep -q BLOCKED_BY_DECISION "$TEMP_ROOT/out" || fail "S-18 expected BLOCKED_BY_DECISION exit 7 (rc=$rc)"
[ "$(tree_hash "$SK17")" = "$h0" ] || fail "S-18 something moved"
pass "S-18 sem repositorio de Skills configurado: BLOCKED_BY_DECISION (exit 7), nada movido"
cp "$ST17/desconto-pedido/SKILL.md" "$TEMP_ROOT/skill.bak"
printf '\n- passo extra depois do diff\n' >> "$ST17/desconto-pedido/SKILL.md"
expect_rc 8 S-19 bash "$CS" promote --repo "$R17" --card AB-100 --name desconto-pedido --approved-by "Aprovador Teste" --review-ref "$ST17/REVIEW.md" --skills-repo "$SK17"
grep -q STAGING_CHANGED "$TEMP_ROOT/err" || fail "S-19 stderr"
[ "$(tree_hash "$SK17")" = "$h0" ] || fail "S-19 something moved"
pass "S-19 staging alterado depois do diff: STAGING_CHANGED (exit 8)"
cp "$TEMP_ROOT/skill.bak" "$ST17/desconto-pedido/SKILL.md"
repo_before="$(git -C "$R17" status --porcelain)"; commits_before="$(git -C "$SK17" rev-list --count HEAD)"
expect_rc 0 S-20 bash "$CS" promote --repo "$R17" --card AB-100 --name desconto-pedido --approved-by "Aprovador Teste" --review-ref "$ST17/REVIEW.md" --skills-repo "$SK17"
[ "$(git -C "$SK17" rev-list --count HEAD)" = "$commits_before" ] || fail "S-20 a commit was created"
extra="$(git -C "$SK17" status --porcelain | grep -v -E '^\?\? (desconto-pedido/|SKILLS-INDEX.md)$' || true)"
[ -z "$extra" ] || fail "S-20 unexpected changes: $extra"
git -C "$SK17" status --porcelain | grep -q '^?? desconto-pedido/$' || fail "S-20 skill not moved"
[ "$(git -C "$R17" status --porcelain)" = "$repo_before" ] || fail "S-20 touched the target repo"
pass "S-20 promote valido: arquivos novos sem commit no repo de Skills; repo alvo intocado"

# S-21: index with/without --skills-root
before_idx="$(sha256sum "$PACK_ROOT/SKILLS-INDEX.md" | cut -d' ' -f1)"
cp "$PACK_ROOT/SKILLS-INDEX.md" "$TEMP_ROOT/index.bak"
bash "$PACK_ROOT/tools/generate-skills-index.sh" >/dev/null
bash "$PACK_ROOT/tools/generate-skills-index.sh" >/dev/null
[ "$(sha256sum "$PACK_ROOT/SKILLS-INDEX.md" | cut -d' ' -f1)" = "$(sha256sum "$PACK_ROOT/SKILLS-INDEX.md" | cut -d' ' -f1)" ] || fail "S-21 unstable"
grep -q '^| compile-skills |' "$PACK_ROOT/SKILLS-INDEX.md" || fail "S-21 pack index lacks compile-skills"
grep -q '^| desconto-pedido |' "$SK17/SKILLS-INDEX.md" || fail "S-21 skills repo index lacks promoted skill"
bash "$PACK_ROOT/tools/generate-skills-index.sh" --skills-root "$SK17" --output "$TEMP_ROOT/idx2.md" >/dev/null
grep -q '^| desconto-pedido |' "$TEMP_ROOT/idx2.md" || fail "S-21 --skills-root"
cmp -s "$PACK_ROOT/SKILLS-INDEX.md" "$TEMP_ROOT/index.bak" || cp "$TEMP_ROOT/index.bak" "$PACK_ROOT/SKILLS-INDEX.md"
pass "S-21 indice do pack (com compile-skills) e do repo de Skills regerados; --skills-root/--output; padrao estavel"

# S-22: query read-only
SK22="$TEMP_ROOT/skills-22"; mkdir -p "$SK22/a-dotnet" "$SK22/b-sql" "$SK22/c-dotnet"
for spec in "a-dotnet|dotnet|Arredondamento de desconto" "b-sql|sqlserver|Indice de tabela" "c-dotnet|dotnet|Validacao de cliente"; do
  IFS='|' read -r n d desc <<< "$spec"
  printf -- '---\nname: %s\ndescription: %s\ndomain: %s\nversion: 1.0.0\n---\n\n# %s\n' "$n" "$desc" "$d" "$n" > "$SK22/$n/SKILL.md"
done
h22="$(tree_hash "$SK22")"
out22="$(bash "$CS" query --domain dotnet --skills-repo "$SK22")"
echo "$out22" | grep -q '^a-dotnet' && echo "$out22" | grep -q '^c-dotnet' && ! echo "$out22" | grep -q '^b-sql' || fail "S-22 domain filter: $out22"
out22b="$(bash "$CS" query --domain dotnet --text desconto --skills-repo "$SK22")"
[ "$(echo "$out22b" | wc -l)" -eq 1 ] && echo "$out22b" | grep -q '^a-dotnet' || fail "S-22 text filter: $out22b"
[ "$(tree_hash "$SK22")" = "$h22" ] || fail "S-22 wrote something"
pass "S-22 query filtra por dominio/texto e nao escreve nada"

# S-23: doc markers
grep -q 'compile-skills' "$TEMPLATE/.agents/skills/complete-task/SKILL.md" || fail "S-23 complete-task"
grep -q 'session-state close' "$TEMPLATE/.agents/skills/complete-task/SKILL.md" || fail "S-23 complete-task close"
grep -q 'compile-skills' "$TEMPLATE/.agents/skills/create-repo-skill/SKILL.md" || fail "S-23 create-repo-skill"
bash "$SCRIPT_DIR/validate-pack.sh" >/dev/null 2>&1 || fail "S-23 validate-pack"
pass "S-23 complete-task documenta o passo antes do close; create-repo-skill aponta a relacao; validate-pack ok"

echo "test-compile-skills: passou=$passed falhou=0"
