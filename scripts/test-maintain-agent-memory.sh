#!/usr/bin/env bash
# Filtro de evidência 6.3.1: contrato + fixture "sem fechamento, nada é gravado".
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PACK_ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
TEMPLATE="$PACK_ROOT/repo-template"
FIX="$PACK_ROOT/tests/fixtures/learning-evidence/open-cycle"
TEMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/ef-learning-evidence.XXXXXX")"
trap 'case "$TEMP_ROOT" in "${TMPDIR:-/tmp}"/ef-learning-evidence.*) rm -rf -- "$TEMP_ROOT" ;; esac' EXIT

passed=0
fail() { echo "FALHOU: $*" >&2; exit 1; }
pass() { passed=$((passed + 1)); echo "PASSOU: $*"; }

need() {
  local file="$1" marker="$2"
  grep -Fq "$marker" "$file" || fail "$(realpath --relative-to="$PACK_ROOT" "$file") falta o marcador: $marker"
}

SKILL="$TEMPLATE/.agents/skills/maintain-agent-memory/SKILL.md"
HARNESS="$TEMPLATE/.agents/skills/harness-cycle/SKILL.md"
COMPLETE="$TEMPLATE/.agents/skills/complete-task/SKILL.md"
ROLES="$TEMPLATE/docs/engineering-flow/roles-and-handoffs.md"
WORKFLOW="$TEMPLATE/docs/engineering-flow/workflow.md"
BUGS="$TEMPLATE/docs/ai/recurring-bugs.md"
AGENTS="$TEMPLATE/AGENTS.md"
P06="$TEMPLATE/prompts/06-update-agent-memory.md"
P11="$TEMPLATE/prompts/11-complete-task.md"
P12="$TEMPLATE/prompts/12-implementor-harness.md"
P13="$TEMPLATE/prompts/13-tester-harness.md"

# Contrato: escritor único depois do Gate 2; sem escrita no PASSED
need "$SKILL" "Single writer, after Gate 2"
need "$SKILL" "If either is missing, write nothing"
need "$SKILL" "complete-task"
need "$SKILL" "There is no second write when \`harness-cycle\` finishes \`PASSED\`"
need "$COMPLETE" "único escritor"
need "$COMPLETE" "Após o Gate 2"
need "$COMPLETE" "Não grave no \`PASSED\` pré-Gate 2"
need "$HARNESS" "do not write"
need "$HARNESS" "single writer"
need "$WORKFLOW" "único escritor"
need "$P11" "filtro de evidência"
need "$P11" "compile-skills"
need "$P06" "after Gate 2"
need "$P12" "fecha a lição com a suíte que você mesmo rodou"
need "$P13" "nunca é escritor"
pass "L-01/I-01/I-07: escritor único após Gate 2; prompts 11/12/13/06 citam o filtro"

# I-02 revalidação independente
need "$SKILL" "Independent revalidation"
need "$SKILL" "a role different from the author of the correction"
need "$SKILL" "cannot"
need "$SKILL" "test-status.json"
need "$SKILL" "passed=true"
need "$WORKFLOW" "revalidação independente"
need "$P12" "revalidação independente"
pass "I-02: revalidação independente (quem valida + artefato); Implementor não fecha com a própria suíte"

# I-03: Tester não é encaminhado para maintain-agent-memory
if grep -E '^\| `Tester`' "$ROLES" | grep -Fq 'maintain-agent-memory'; then
  fail "I-03: roles-and-handoffs.md ainda encaminha origem Tester para maintain-agent-memory"
fi
need "$ROLES" "O Tester e os demais subagentes só propõem candidatos em \`EVIDENCIA.md\`; nunca disparam a skill."
need "$ROLES" "o Tester nunca é escritor"
need "$P13" "nunca é escritor"
pass "I-03: mapa de transições não encaminha Tester para maintain-agent-memory"

# I-05 ef_scan
need "$SKILL" "ef_scan"
need "$SKILL" "If the scan is dirty, refuse the write"
need "$WORKFLOW" "ef_scan"
need "$P06" "ef_scan"
pass "I-05: scan de PII/segredos ligado a ef_scan; scan sujo recusa a escrita"

# I-06: não gravar AGENTS.md no PASSED / no hook automático
need "$SKILL" "Do not write to \`AGENTS.md\` in this automatic hook"
need "$SKILL" "Writing \`AGENTS.md\` before Gate 2 risks \`verify-envelope\` exit 11"
need "$HARNESS" "do not write"
need "$HARNESS" "AGENTS.md"
need "$COMPLETE" "Não grave em \`AGENTS.md\` neste hook"
if grep -Fq 'Convenção curta: `AGENTS.md`' "$SKILL"; then
  fail "I-06: skill ainda lista AGENTS.md como destino curto do hook"
fi
if grep -Fq 'Convenção visual: `AGENTS.md`' "$SKILL"; then
  fail "I-06: skill ainda lista AGENTS.md como destino visual do hook"
fi
pass "I-06: hook automático não grava lição em AGENTS.md (destino docs/ai)"

# I-01 chave de idempotência
need "$SKILL" "idempotency / dedupe key"
need "$SKILL" "tipo + escopo + causa"
need "$WORKFLOW" "chave de idempotência"
need "$BUGS" "Dedupe-Key"
pass "I-01: chave de idempotência tipo+escopo+causa; reexecução atualiza"

# MINOR
need "$AGENTS" "CNPJ"
need "$AGENTS" "e-mail pessoal"
need "$AGENTS" "telefone"
need "$AGENTS" "tokens"
need "$AGENTS" "connection strings"
if grep -Fq 'Confidence: confirmed / suspected' "$BUGS"; then
  fail "M-02: template ainda admite Confidence suspected"
fi
if grep -q 'Guarde fatos duráveis verificados em memória' "$COMPLETE"; then
  fail "M-04: complete-task ainda manda guardar memória antes do filtro"
fi
# §4.6 não deve repetir a tabela de 4 linhas
if awk '/### 4.6 /,/^---$/' "$ROLES" | grep -Fq '| Analista de segurança |'; then
  fail "M-01: §4.6 ainda repete a tabela por papel"
fi
pass "MINOR: PII alinhada no AGENTS.md; template sem suspected; complete-task unificado; §4.6 só remete à skill"

# Tipos (L-02): 6 linhas na tabela da skill
for tipo in Implementor Tester "Analista de segurança" "Analista funcional" "Designer UX" Desenvolvedor; do
  grep -Fq "| $tipo |" "$SKILL" || fail "tabela da skill sem o tipo: $tipo"
done
pass "L-02: tabela cobre os 6 tipos"

# Fixture I-04: aplicar o filtro (mesmo contrato da skill) e provar que sem fechamento nada é gravado
[ -d "$FIX" ] || fail "fixture ausente: $FIX"
[ -f "$FIX/lesson-candidate.env" ] || fail "fixture sem lesson-candidate.env"

tree_hash() {
  (cd "$1" && find docs/ai AGENTS.md -type f | LC_ALL=C sort | xargs -r sha256sum | sha256sum | cut -d' ' -f1)
}

# maybe_write: só grava se ABERTURA=1, FECHAMENTO=1 e EF_SCAN_CLEAN=1; nunca toca AGENTS.md
maybe_write() {
  local repo="$1"
  # shellcheck disable=SC1091
  set -a
  # shellcheck disable=SC1090
  source "$repo/lesson-candidate.env"
  set +a
  if [ "${ABERTURA:-0}" != "1" ] || [ "${FECHAMENTO:-0}" != "1" ] || [ "${EF_SCAN_CLEAN:-0}" != "1" ]; then
    echo "nothing written: missing closing evidence or dirty scan"
    return 0
  fi
  local dest="$repo/${DESTINO}"
  mkdir -p "$(dirname "$dest")"
  local key
  key="$(printf '%s\n%s\n%s' "$(printf '%s' "$TIPO" | tr '[:upper:]' '[:lower:]' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')" \
    "$(printf '%s' "$ESCOPO" | tr '[:upper:]' '[:lower:]' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')" \
    "$(printf '%s' "$CAUSA" | tr '[:upper:]' '[:lower:]' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')" | sha256sum | awk '{print $1}')"
  if grep -Fq "Dedupe-Key: $key" "$dest" 2>/dev/null; then
    printf '\nUpdated existing lesson Dedupe-Key: %s\n' "$key" >> "$dest"
  else
    printf '\n## Lesson\nDedupe-Key: %s\n' "$key" >> "$dest"
  fi
}

# Caso negativo (fixture oficial): ciclo aberto → destinos inalterados, inclusive AGENTS.md
NEG="$TEMP_ROOT/open-cycle"
mkdir -p "$NEG"
cp -a "$FIX/." "$NEG/"
hash_before="$(tree_hash "$NEG")"
agents_before="$(sha256sum "$NEG/AGENTS.md" | awk '{print $1}')"
bugs_before="$(sha256sum "$NEG/docs/ai/recurring-bugs.md" | awk '{print $1}')"
out="$(maybe_write "$NEG")"
hash_after="$(tree_hash "$NEG")"
agents_after="$(sha256sum "$NEG/AGENTS.md" | awk '{print $1}')"
bugs_after="$(sha256sum "$NEG/docs/ai/recurring-bugs.md" | awk '{print $1}')"
[ "$hash_before" = "$hash_after" ] || fail "I-04: ciclo aberto alterou docs/ai ou AGENTS.md"
[ "$agents_before" = "$agents_after" ] || fail "I-04: AGENTS.md foi alterado sem fechamento"
[ "$bugs_before" = "$bugs_after" ] || fail "I-04: recurring-bugs.md foi alterado sem fechamento"
printf '%s' "$out" | grep -Fq 'nothing written: missing closing evidence' || fail "I-04: filtro não recusou a escrita"
pass "I-04 fixture open-cycle: sem fechamento, nada é gravado em docs/ai nem em AGENTS.md"

# Controle positivo do avaliador (cópia temporária com FECHAMENTO=1): a escrita ocorreria
POS="$TEMP_ROOT/closed-control"
mkdir -p "$POS"
cp -a "$FIX/." "$POS/"
sed -i 's/^FECHAMENTO=0$/FECHAMENTO=1/' "$POS/lesson-candidate.env"
maybe_write "$POS" >/dev/null
grep -q 'Dedupe-Key:' "$POS/docs/ai/recurring-bugs.md" || fail "controle positivo: lição deveria ter sido gravada em docs/ai"
if ! cmp -s "$FIX/AGENTS.md" "$POS/AGENTS.md"; then
  fail "controle positivo: AGENTS.md não deveria ser gravado"
fi
# Reexecução com a mesma chave atualiza, não duplica
maybe_write "$POS" >/dev/null
count="$(grep -c '^Dedupe-Key:' "$POS/docs/ai/recurring-bugs.md" || true)"
[ "$count" -eq 1 ] || fail "idempotência: esperava 1 Dedupe-Key, encontrou $count"
grep -q 'Updated existing lesson' "$POS/docs/ai/recurring-bugs.md" || fail "idempotência: reexecução deveria atualizar"
pass "controle: com fechamento grava em docs/ai (não em AGENTS.md); reexecução atualiza a mesma chave"

echo "test-maintain-agent-memory.sh: passou=$passed falhou=0"
exit 0
