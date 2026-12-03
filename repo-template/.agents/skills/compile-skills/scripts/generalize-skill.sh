#!/usr/bin/env bash
# generalize-skill.sh: deterministic generalization scan for compile-skills.
# Never prints matched values: only counts per category.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

usage() {
  cat <<'USAGE'
Usage:
  generalize-skill.sh --apply --dir <path> [--report <file>]   rewrite text files, then re-scan
  generalize-skill.sh --check --dir <path> [--report <file>]   scan only (no writes besides the report)

Exit codes: 0 clean | 4 GENERALIZATION_BLOCKED (residue > 0) | 2 usage error
Optional external denylist (outside the repo): EF_SKILLS_DENYLIST_FILE (one term per line).
USAGE
}

mode=""; dir=""; report=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) mode="apply"; shift ;;
    --check) mode="check"; shift ;;
    --dir) dir="${2:?--dir requires a value}"; shift 2 ;;
    --report) report="${2:?--report requires a value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done
[ -n "$mode" ] && [ -d "$dir" ] || { usage >&2; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo "generalize-skill.sh requires python3." >&2; exit 1; }
DIR="$(cd "$dir" && pwd -P)"

secret_masked=0
if [ "$mode" = "apply" ]; then
  # Pass 1: reuse ef_mask (harness-cycle) for secret-like values; only when available.
  EF_SECRETS="$SCRIPT_DIR/../../harness-cycle/scripts/ef-secrets.sh"
  if [ -f "$EF_SECRETS" ]; then
    # shellcheck source=/dev/null
    source "$EF_SECRETS"
    if ef_load_secrets "$DIR" "$DIR/.ef-no-logs" >/dev/null 2>&1; then
      while IFS= read -r -d '' f; do
        cnt="$(mktemp)"
        tmp="$(mktemp)"
        if ef_mask --count-file "$cnt" < "$f" > "$tmp" 2>/dev/null; then
          n="$(cat "$cnt" 2>/dev/null || echo 0)"
          if [ "${n:-0}" -gt 0 ]; then cat "$tmp" > "$f"; secret_masked=$((secret_masked + n)); fi
        fi
        rm -f "$cnt" "$tmp"
      done < <(find "$DIR" -type f \( -name '*.md' -o -name '*.txt' -o -name '*.sh' -o -name '*.ps1' -o -name '*.json' -o -name '*.yaml' -o -name '*.yml' \) -print0)
    fi
  fi
fi

set +e
EF_GEN_MODE="$mode" EF_GEN_DIR="$DIR" EF_GEN_REPORT="$report" EF_GEN_MASKED="$secret_masked" python3 - <<'PY'
import os, re, sys

mode, root, report = os.environ["EF_GEN_MODE"], os.environ["EF_GEN_DIR"], os.environ["EF_GEN_REPORT"]
masked = int(os.environ.get("EF_GEN_MASKED", "0") or 0)

deny = []
dfile = os.environ.get("EF_SKILLS_DENYLIST_FILE", "")
if dfile and os.path.isfile(dfile):
    with open(dfile, encoding="utf-8") as fh:
        deny = [l.strip() for l in fh if l.strip() and not l.startswith("#")]

# (category, regex, placeholder) - order matters
rules = [
    ("connection-string", re.compile(r"(?i)\b(?:Server|Data Source|Host)=[^;\n]+;[^\n]*"), "<CONNECTION_STRING>"),
    ("token", re.compile(r"(?i)\bbearer\s+[A-Za-z0-9._~+/=-]{8,}|\bgh[pousr]_[A-Za-z0-9]{20,}|\bsk-[A-Za-z0-9]{20,}|\bAKIA[0-9A-Z]{16}\b"), "<TOKEN>"),
    ("cnpj", re.compile(r"\b\d{2}\.\d{3}\.\d{3}/\d{4}-\d{2}\b"), "<CNPJ>"),
    ("cpf", re.compile(r"\b\d{3}\.\d{3}\.\d{3}-\d{2}\b"), "<CPF>"),
    ("email", re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b"), "<EMAIL>"),
    ("telefone", re.compile(r"\(\d{2}\)\s?9?\d{4}-?\d{4}\b|\+55\s?\d{2}\s?9?\d{4}-?\d{4}\b"), "<TELEFONE>"),
    ("ip-host", re.compile(r"\b(?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3}\b|\b[A-Za-z0-9-]+\.(?:local|corp|internal|lan)\b"), "<HOST>"),
    ("caminho-maquina", re.compile(r"\b[A-Za-z]:\\(?:Users|Repositorios|repo)\\[^\s`'\"]*|/home/[^\s`'\"]+|/Users/[^\s`'\"]+"), "<CAMINHO>"),
    ("card-id", re.compile(r"\bAB-\d+\b"), "AB-<ID>"),
]
for term in deny:
    rules.append(("denylist", re.compile(re.escape(term), re.I), "<Cliente>"))
mask_re = re.compile(r"\[EF-MASKED\]")

def text_files():
    for base, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d != ".git"]
        for f in sorted(files):
            if f.endswith((".md", ".txt", ".sh", ".ps1", ".json", ".yaml", ".yml")):
                yield os.path.join(base, f)

replaced = {}
if mode == "apply":
    for path in text_files():
        with open(path, encoding="utf-8", newline="") as fh:
            data = fh.read()
        orig = data
        data, n = mask_re.subn("<SEGREDO>", data)
        if n: replaced["segredo-mascarado"] = replaced.get("segredo-mascarado", 0) + n
        for cat, rx, ph in rules:
            data, n = rx.subn(ph, data)
            if n: replaced[cat] = replaced.get(cat, 0) + n
        if data != orig:
            with open(path, "w", encoding="utf-8", newline="") as fh:
                fh.write(data)

residual = {}
for path in text_files():
    with open(path, encoding="utf-8", newline="") as fh:
        data = fh.read()
    n = len(mask_re.findall(data))
    if n: residual["segredo-mascarado"] = residual.get("segredo-mascarado", 0) + n
    for cat, rx, ph in rules:
        n = len(rx.findall(data))
        # placeholders never match their own rule, except none; keep strict
        if n: residual[cat] = residual.get(cat, 0) + n
total_res = sum(residual.values())
lines = ["# Relatório de generalização", "", f"- Modo: {mode}", f"- Valores mascarados por ef_mask: {masked}", "", "## Substituições por categoria (nunca o valor)", ""]
if replaced:
    lines += [f"- {k}: {v}" for k, v in sorted(replaced.items())]
else:
    lines.append("- (nenhuma)")
lines += ["", "## Resíduo por categoria", ""]
if residual:
    lines += [f"- {k}: {v}" for k, v in sorted(residual.items())]
else:
    lines.append("- (nenhum)")
lines += ["", f"Resultado: {'GENERALIZATION_BLOCKED' if total_res else 'LIMPO'} (resíduo={total_res})", ""]
out = "\n".join(lines)
if report:
    os.makedirs(os.path.dirname(os.path.abspath(report)), exist_ok=True)
    with open(report, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(out)
print(f"generalize: mode={mode} replaced={sum(replaced.values())} residual={total_res}")
if total_res:
    print("GENERALIZATION_BLOCKED", file=sys.stderr)
    sys.exit(4)
PY
rc=$?
exit $rc
