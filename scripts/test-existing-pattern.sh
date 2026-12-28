#!/usr/bin/env bash
# SpecGuard 6.3.3: tela nova segue o padrão visual do sistema existente (contrato de texto em 4 alvos).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PACK_ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
TEMPLATE="$PACK_ROOT/repo-template"

passed=0
fail() { echo "FALHOU: $*" >&2; exit 1; }
pass() { passed=$((passed + 1)); echo "PASSOU: $*"; }

need() {
  local file="$1" marker="$2"
  grep -Fq -- "$marker" "$file" || fail "$(realpath --relative-to="$PACK_ROOT" "$file") falta o marcador: $marker"
}

WEB_DOTNET="$TEMPLATE/.agents/skills/web-dotnet/SKILL.md"
FRONTEND="$TEMPLATE/.agents/agents/frontend-web.md"
WEB_APP="$TEMPLATE/.agents/skills/web-app/SKILL.md"
MOBILE="$TEMPLATE/.agents/skills/mobile-app/SKILL.md"

# Ordem de busca exigida pelo plano (P-01): documentado -> layout/master page/tema/CSS/componentes -> tela mais parecida.
check_order_en() {
  local file="$1" line a b c
  line="$(grep -F 'search for the existing visual pattern in this order' "$file" | head -n 1 || true)"
  [ -n "$line" ] || fail "$(basename "$(dirname "$file")")/$(basename "$file") sem a busca do padrão visual"
  a="$(printf '%s' "$line" | grep -boF "(1) the project's documented visual pattern" | cut -d: -f1 || true)"
  b="$(printf '%s' "$line" | grep -boF "(2) the layout, master page, theme, shared CSS, and components already in use" | cut -d: -f1 || true)"
  c="$(printf '%s' "$line" | grep -boF "(3) the most similar existing screen" | cut -d: -f1 || true)"
  [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] || fail "$file: faltam etapas da ordem de busca"
  [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] || fail "$file: ordem de busca fora do plano (documentado, layout/tema, tela mais parecida)"
}

check_order_pt() {
  local file="$1" line a b c
  line="$(grep -F 'procure o padrão visual existente nesta ordem' "$file" | head -n 1 || true)"
  [ -n "$line" ] || fail "$file sem a busca do padrão visual"
  a="$(printf '%s' "$line" | grep -boF "(1) o padrão visual documentado do projeto" | cut -d: -f1 || true)"
  b="$(printf '%s' "$line" | grep -boF "(2) o layout, master page, tema, CSS compartilhado e componentes já usados" | cut -d: -f1 || true)"
  c="$(printf '%s' "$line" | grep -boF "(3) a tela existente mais parecida" | cut -d: -f1 || true)"
  [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] || fail "$file: faltam etapas da ordem de busca"
  [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] || fail "$file: ordem de busca fora do plano (documentado, layout/tema, tela mais parecida)"
}

check_en() {
  local file="$1"
  need "$file" "creates a new screen, or a screen with no clear equivalent, in a repository that already has a UI"
  check_order_en "$file"
  need "$file" "record in the plan which screen or file was the reference"
  need "$file" "copy the structure, spacing, components, and states of that reference"
  need "$file" "do not design by guesswork: ask the human for a reference screen and wait"
  need "$file" "Only if the human says there is no reference"
  need "$file" "use a neutral minimum and state that explicitly in the plan for approval"
  need "$file" "Do not adopt Apple, Material, Fluent, or Carbon as the system's visual"
  need "$file" "always prevails over any external guide"
  need "$file" "must not change routes, binding, rules, or content"
}

check_pt() {
  local file="$1"
  need "$file" "cria uma tela nova, ou uma tela sem equivalente claro, num repositório que já tem interface"
  check_order_pt "$file"
  need "$file" "registre no plano qual tela ou arquivo serviu de referência"
  need "$file" "copie estrutura, espaçamento, componentes e estados dessa referência"
  need "$file" "não desenhe no chute: peça ao humano uma tela de referência e espere"
  need "$file" "Só se o humano disser que não há referência"
  need "$file" "use um mínimo neutro e deixe isso explícito no plano para aprovação"
  need "$file" "não adote Apple, Material, Fluent ou Carbon como visual do sistema"
  need "$file" "sempre prevalece sobre qualquer guia externo"
  need "$file" "não deve mudar rota, binding, regra ou conteúdo"
}

check_en "$WEB_DOTNET"
# A regra entra no passo 2 de web-dotnet.
grep -E '^2\. ' "$WEB_DOTNET" | grep -Fq 'ask the human for a reference screen and wait' || fail "web-dotnet: a regra não está no passo 2"
pass "P-01..P-04/P-08: web-dotnet passo 2 busca o padrão, registra a referência, pede tela de referência e espera"

check_en "$FRONTEND"
pass "P-05: frontend-web traz a mesma regra"

check_pt "$WEB_APP"
need "$WEB_APP" "SPA, HTML ou ASP clássico"
pass "P-06: web-app traz a frase equivalente para SPA, HTML e ASP clássico"

check_pt "$MOBILE"
need "$MOBILE" "tela nova em app existente"
pass "P-07: mobile-app traz a frase equivalente para tela nova em app existente"

# Fora de escopo: nenhum arquivo de tema ou opção de layout novo no template.
if find "$TEMPLATE" -iname '*theme*' -o -iname '*tema*' | grep -q .; then
  fail "P-09: arquivo de tema encontrado no repo-template"
fi
pass "P-09: nenhum arquivo de tema no repo-template"

echo "test-existing-pattern.sh: passou=$passed falhou=0"
exit 0
