#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=ef-secrets.sh
source "$SCRIPT_DIR/ef-secrets.sh"

usage() {
  cat <<'USAGE'
Usage:
  supervise-harness.sh --card-id <AB-ID> [--demand-type Bug|Feature|Refactor] [--max-retries 3] \
    (--implementor-cmd <cmd> | --harness <agy|claude|grok> [--harness-args <flags>]) \
    --test-cmd <cmd> [--r0-red-cmd <cmd>] [--skip-r0-red] [--task-spec <file>] [--repo <path>]
USAGE
}

card_id=""
demand_type="Bug"
max_retries=3
implementor_cmd="${EF_IMPLEMENTOR_CMD:-}"
harness="${EF_HARNESS:-}"
harness_args="${EF_HARNESS_ARGS:-}"
test_cmd="${EF_TEST_CMD:-}"
r0_red_cmd=""
skip_r0_red=false
task_spec=""
repo="."

while [ "$#" -gt 0 ]; do
  case "$1" in
    --card-id) card_id="${2:?--card-id requires a value}"; shift 2 ;;
    --demand-type) demand_type="${2:?--demand-type requires a value}"; shift 2 ;;
    --max-retries) max_retries="${2:?--max-retries requires a value}"; shift 2 ;;
    --implementor-cmd) implementor_cmd="${2:?--implementor-cmd requires a value}"; shift 2 ;;
    --harness) harness="${2:?--harness requires a value}"; shift 2 ;;
    --harness-args) harness_args="${2:?--harness-args requires a value}"; shift 2 ;;
    --test-cmd) test_cmd="${2:?--test-cmd requires a value}"; shift 2 ;;
    --r0-red-cmd) r0_red_cmd="${2:?--r0-red-cmd requires a value}"; shift 2 ;;
    --skip-r0-red) skip_r0_red=true; shift ;;
    --task-spec) task_spec="${2:?--task-spec requires a value}"; shift 2 ;;
    --repo) repo="${2:?--repo requires a value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[ -n "$card_id" ] || { echo "Error: --card-id is required." >&2; exit 2; }
if [ -z "$harness" ] && [ -z "$implementor_cmd" ]; then
  echo "Error: --harness or --implementor-cmd is required." >&2
  exit 2
fi
[ -n "$test_cmd" ] || { echo "Error: --test-cmd is required." >&2; exit 2; }

REPO_ROOT="$(cd "$repo" && pwd -P)"
HARNESS_LOG_DIR="${EF_HARNESS_LOG_DIR:-$REPO_ROOT/.agent-pack/logs/$card_id}"
ef_load_secrets "$REPO_ROOT" "$HARNESS_LOG_DIR" || exit $?

rm -f -- "$REPO_ROOT/.agent-pack/.runtime/test-status.json"

ef_breaker_check "$REPO_ROOT" "$card_id" || exit $?

if [ "$demand_type" = "Bug" ] && [ "$skip_r0_red" != true ]; then
  effective_r0_cmd="${r0_red_cmd:-$test_cmd}"
  echo "========================================================"
  echo "Fase Pre-Fix: Validando R0-RED para o Card $card_id"
  echo "========================================================"
  set +e
  bash "$SCRIPT_DIR/run-tester.sh" \
    --card-id "$card_id" \
    --demand-type "$demand_type" \
    --phase r0-red \
    --test-cmd "$effective_r0_cmd" \
    --repo "$REPO_ROOT"
  r0_rc=$?
  set -e
  if [ "$r0_rc" -ne 0 ]; then
    exit "$r0_rc"
  fi
fi

skill_name='$feature-slice'
case "$demand_type" in
  Bug) skill_name='$bugfix' ;;
  Refactor) skill_name='$refactor' ;;
esac

attempt=1
success=false
while [ "$attempt" -le "$max_retries" ]; do
  ef_breaker_check "$REPO_ROOT" "$card_id" || exit $?
  echo "========================================================"
  echo "Ciclo de Harness: Tentativa $attempt de $max_retries (Card: $card_id)"
  echo "========================================================"
  export EF_ATTEMPT="$attempt"

  imp_args=(--card-id "$card_id" --skill "$skill_name" --repo "$REPO_ROOT")
  if [ -n "$harness" ]; then
    imp_args+=(--harness "$harness")
    [ -n "$harness_args" ] && imp_args+=(--harness-args "$harness_args")
  else
    imp_args+=(--harness-cmd "$implementor_cmd")
  fi
  [ -n "$task_spec" ] && imp_args+=(--task-spec "$task_spec")

  set +e
  bash "$SCRIPT_DIR/run-implementor.sh" "${imp_args[@]}"
  imp_rc=$?
  set -e
  if [ "$imp_rc" -ne 0 ]; then
    exit "$imp_rc"
  fi
  set +e
  ef_record_spend "$REPO_ROOT" "$HARNESS_LOG_DIR/${card_id}_implementor_attempt${attempt}.jsonl"
  spend_rc=$?
  set -e
  if [ "$spend_rc" -eq 16 ]; then
    ef_breaker_check "$REPO_ROOT" "$card_id" || exit $?
    exit 16
  fi

  set +e
  bash "$SCRIPT_DIR/run-tester.sh" \
    --card-id "$card_id" \
    --demand-type "$demand_type" \
    --phase validate \
    --test-cmd "$test_cmd" \
    --repo "$REPO_ROOT"
  test_rc=$?
  set -e

  if [ "$test_rc" -eq 0 ]; then
    success=true
    break
  fi

  if [ "$test_rc" -eq 6 ]; then
    echo "Erro critico: SECRET_IN_LOG detectado (exit 6). Abortando supervisor imediatamente." >&2
    exit 6
  fi

  echo "Aviso: Testes falharam na tentativa $attempt. Retornando feedback para o Implementor..." >&2
  attempt=$((attempt + 1))
done

if [ "$success" = true ]; then
  echo ""
  echo "[HARNESS CONCLUIDO COM SUCESSO]"
  echo "Evidencias disponiveis em: .agent-pack/evidencias/$card_id/EVIDENCIA.md"
  echo "Aguardando aprovacao humana (Gate 2) para o Implementor realizar o commit."
  exit 0
else
  echo "" >&2
  echo "[UNABLE_TO_VALIDATE] Limite de $max_retries tentativas atingido sem aprovacao nos testes para o Card $card_id." >&2
  exit 1
fi
