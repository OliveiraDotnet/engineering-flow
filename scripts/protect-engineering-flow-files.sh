#!/usr/bin/env bash
set -euo pipefail
repo="${1:?repository path required}"
shift
mode="apply"
pack_mode=""
extra_flag=""
extra_patterns=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --pack-mode)
      pack_mode="${2:?Missing value for --pack-mode}"
      shift 2
      ;;
    --extra-pattern)
      [ "$#" -ge 2 ] || { echo "Missing value for --extra-pattern" >&2; exit 1; }
      extra_patterns+=("$2")
      shift 2
      ;;
    resolve-mode|apply|check|dry-run|unignore-agents-md|unignore-agents-md-dry-run)
      mode="$1"
      shift
      ;;
    --dry-run)
      extra_flag="--dry-run"
      shift
      ;;
    *)
      if [ -z "$extra_flag" ]; then extra_flag="$1"; fi
      shift
      ;;
  esac
done
path="$repo/.gitignore"
[ ! -L "$path" ] && { [ ! -e "$path" ] || [ -f "$path" ]; } || { echo 'Linked/non-file .gitignore cannot be protected safely.' >&2; exit 1; }
if [ -f "$path" ]; then
  # Never transcode existing bytes. Reject NUL text; verify UTF-8 when iconv exists.
  if ! cmp -s "$path" <(tr -d '\000' < "$path"); then echo 'Non UTF-8 .gitignore needs a reviewed encoding-preserving change.' >&2; exit 1; fi
  if command -v iconv >/dev/null 2>&1 && ! iconv -f UTF-8 -t UTF-8 "$path" >/dev/null 2>&1; then echo 'Non UTF-8 .gitignore needs a reviewed encoding-preserving change.' >&2; exit 1; fi
fi

versioned_marker='# SpecGuard: pack versionado'
local_marker='# SpecGuard: clean install; only AGENTS.md stays versionable.'
marker=""
if [ -f "$path" ]; then
  marker="$(sed $'s/\r$//' "$path" | awk -v v="$versioned_marker" -v l="$local_marker" '$0 == v || $0 == l {last=$0} END {print last}')"
fi
tracked=""
if [ -e "$repo/.git" ] && { [ "$mode" = resolve-mode ] || [ "$pack_mode" = versioned ]; }; then
  tracked="$(git -C "$repo" ls-files -- .agents/tools/verify-envelope.ps1 .agents/tools/verify-envelope.sh .agent-pack/state.txt docs/engineering-flow/workflow.md .agents/skills/harness-cycle/SKILL.md prompts/13-tester-harness.md .agents/skills/bugfix/SKILL.md)"
fi
if [ "$mode" = resolve-mode ]; then
  detected=local
  if [ -n "$tracked" ] || [ "$marker" = "$versioned_marker" ]; then detected=versioned; fi
  if [ -z "$pack_mode" ] && [ "$extra_flag" != --dry-run ] && [ -t 0 ]; then
    printf 'SpecGuard em %s\n[1] Versionar o pack no Git\n[2] Manter o pack local e versionar somente AGENTS.md\nEscolha [Enter = %s] ' "$repo" "$detected" >&2
    IFS= read -r answer || { echo 'Seleção cancelada.' >&2; exit 1; }
    case "$answer" in 1) pack_mode=versioned ;; 2) pack_mode=local ;; "") ;; *) echo 'Opção inválida. Escolha 1 ou 2.' >&2; exit 1 ;; esac
  fi
  pack_mode="${pack_mode:-$detected}"
  if [ "$pack_mode" = local ] && [ -n "$tracked" ]; then
    echo 'O Git já rastreia arquivos do pack. Revise a migração antes de escolher o modo local.' >&2
    exit 1
  fi
fi
pack_mode="${pack_mode:-local}"
case "$pack_mode" in versioned|local) ;; *) echo 'Use --pack-mode versioned ou --pack-mode local.' >&2; exit 1 ;; esac
if [ "$mode" = resolve-mode ]; then printf '%s\n' "$pack_mode"; exit 0; fi

extract_ignore_source_line() {
  local raw="$1" loc src rest line
  loc="${raw%%$'\t'*}"
  src="${loc%%:*}"
  rest="${loc#*:}"
  line="${rest%%:*}"
  printf '%s:%s' "$src" "$line"
}

if [ "$mode" = "unignore-agents-md" ] || [ "$mode" = "unignore-agents-md-dry-run" ]; then
  unignore_dry_run=false
  if [ "$mode" = "unignore-agents-md-dry-run" ] || [ "$extra_flag" = "--dry-run" ] || [ "$extra_flag" = "dry-run" ]; then
    unignore_dry_run=true
  fi
  command -v git >/dev/null 2>&1 || exit 0
  git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0

  set +e
  git -C "$repo" check-ignore -q -- AGENTS.md
  check_rc=$?
  set -e
  if [ "$check_rc" -eq 1 ]; then
    exit 0
  elif [ "$check_rc" -ne 0 ]; then
    echo "git check-ignore failed with exit code $check_rc" >&2
    exit "$check_rc"
  fi

  ignore_info="$(git -C "$repo" check-ignore -v -- AGENTS.md | head -n 1)"
  source_line="$(extract_ignore_source_line "$ignore_info")"

  if [ "$unignore_dry_run" = true ]; then
    printf 'WOULD-UNIGNORE %s (!AGENTS.md would be appended; was ignored by %s)\n' "$path" "$source_line"
    exit 0
  fi

  if { [ -e "$path" ] && [ ! -w "$path" ]; } || { [ ! -e "$path" ] && [ ! -w "$repo" ]; }; then
    echo '.gitignore is not writable; protection needs a reviewed permission change.' >&2
    exit 1
  fi

  ending=$'\n'
  if [ -f "$path" ] && grep -q $'\r$' "$path"; then ending=$'\r\n'; fi
  {
    if [ -s "$path" ] && [ "$(tail -c 1 "$path" | od -An -tu1 | tr -d ' ')" != 10 ]; then printf '%s' "$ending"; fi
    printf '# SpecGuard: AGENTS.md must stay versionable%s!AGENTS.md%s' "$ending" "$ending"
  } >> "$path"

  printf 'UNIGNORE %s (!AGENTS.md appended; was ignored by %s)\n' "$path" "$source_line"

  set +e
  git -C "$repo" check-ignore -q -- AGENTS.md
  recheck_rc=$?
  set -e
  if [ "$recheck_rc" -eq 0 ]; then
    recheck_info="$(git -C "$repo" check-ignore -v -- AGENTS.md | head -n 1)"
    recheck_source_line="$(extract_ignore_source_line "$recheck_info")"
    printf 'ERROR: AGENTS.md is still ignored after appending !AGENTS.md (%s)\n' "$recheck_source_line" >&2
    exit 5
  fi
  exit 0
fi

patterns=('*.agent-pack.new' '*.agent-pack.backup-*' '.grok/' '.ai-memory.toml' '.engineering-flow-evidence/' 'Planejamento/' 'planejamento/')
overrides=()
if [ "$pack_mode" = versioned ]; then
  heading="$versioned_marker"
  if [ -n "$tracked" ] && git -C "$repo" check-ignore -q --no-index -- .agent-pack/.runtime/task.lock; then
    # Existing versioned projects own their ignore policy.
    patterns=()
    if [ "$marker" = "$local_marker" ] && [ "$mode" = check ]; then
      echo 'O pack é rastreado, mas há regras locais antigas no .gitignore. Revise-as antes de adicionar arquivos novos.' >&2
    fi
  elif [ "$marker" = "$local_marker" ]; then
    overrides=('!/.agents/' '!/prompts/' '!/docs/engineering-flow/' '!/docs/ai/' '!/.agent-pack/' '.agent-pack/*' '!.agent-pack/state.txt')
  else
    patterns+=('.agent-pack/*' '!.agent-pack/state.txt')
  fi
else
  heading="$local_marker"
  patterns+=('.agent-pack/.runtime/' '.agent-pack/.runtime/task.lock' '.agent-pack/*.tmp' '.agent-pack/*.lock' '.agent-pack/logs/' '.agent-pack/cache/' '.agent-pack/tmp/' '.agent-pack/sessions/' '.agent-pack/worktrees/' '.agent-pack/evidencias/' '.grok/sessions/' '.grok/worktrees/')
  local_paths=('.agent-pack/' '.agents/' 'docs/engineering-flow/' 'docs/ai/' 'prompts/')
  if [ "$marker" = "$versioned_marker" ]; then
    overrides=("${local_paths[@]}")
  else
    patterns+=("${local_paths[@]}")
  fi
fi
for ep in ${extra_patterns[@]+"${extra_patterns[@]}"}; do
  [ -n "$ep" ] || continue
  ep="${ep//\\//}"
  already=0
  for existing in "${patterns[@]}"; do
    if [ "$existing" = "$ep" ]; then already=1; break; fi
  done
  [ "$already" -eq 1 ] || patterns+=("$ep")
done
missing=()
for pattern in "${patterns[@]}"; do
  if [ ! -f "$path" ] || ! grep -F -x -q "$pattern" <(sed $'s/\r$//' "$path"); then missing+=("$pattern"); fi
done
missing+=("${overrides[@]}")
[ "${#missing[@]}" -gt 0 ] || exit 0
if { [ -e "$path" ] && [ ! -w "$path" ]; } || { [ ! -e "$path" ] && [ ! -w "$repo" ]; }; then echo '.gitignore is not writable; protection needs a reviewed permission change.' >&2; exit 1; fi
[ "$mode" != check ] || exit 0
if [ "$mode" = dry-run ]; then printf 'IGNORE    %s (%s rules, dry-run)\n' "$path" "${#missing[@]}"; exit 0; fi
ending=$'\n'
if [ -f "$path" ] && grep -q $'\r$' "$path"; then ending=$'\r\n'; fi
{
  if [ -s "$path" ] && [ "$(tail -c 1 "$path" | od -An -tu1 | tr -d ' ')" != 10 ]; then printf '%s' "$ending"; fi
  printf '%s%s%s' "$ending" "$heading" "$ending"
  for pattern in "${missing[@]}"; do printf '%s%s' "$pattern" "$ending"; done
} >> "$path"
printf 'IGNORE    %s (%s generated-file rules added)\n' "$path" "${#missing[@]}"
