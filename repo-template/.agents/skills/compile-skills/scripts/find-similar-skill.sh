#!/usr/bin/env bash
# find-similar-skill.sh: token-overlap similarity between a candidate skill and existing skills.
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  find-similar-skill.sh --candidate <dir-with-SKILL.md> --skills-root <dir> [--skills-root <dir> ...] [--pack-root <dir> ...]

Prints (tab separated): BEST <score> <name> <version> <path>   (best match in --skills-root, or NONE)
                        COLLISION <name> <path>                (same name in --pack-root: managed pack skill)
Score in [0,1]. >= 0.85 same Skill; 0.60-0.85 similar; < 0.60 new.
USAGE
}
candidate=""; roots=(); packs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --candidate) candidate="${2:?}"; shift 2 ;;
    --skills-root) roots+=("${2:?}"); shift 2 ;;
    --pack-root) packs+=("${2:?}"); shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done
[ -f "$candidate/SKILL.md" ] || { usage >&2; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo "requires python3" >&2; exit 1; }
EF_SIM_CAND="$candidate" EF_SIM_ROOTS="$(printf '%s\n' "${roots[@]+"${roots[@]}"}")" EF_SIM_PACKS="$(printf '%s\n' "${packs[@]+"${packs[@]}"}")" python3 - <<'PY'
import os, re

def parse(path):
    text = open(path, encoding="utf-8-sig").read()
    fm, body = {}, text
    m = re.match(r"---\r?\n(.*?)\r?\n---\r?\n?(.*)", text, re.S)
    if m:
        for line in m.group(1).splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                fm[k.strip()] = v.strip()
        body = m.group(2)
    return fm, body

def toks(s):
    return {t for t in re.findall(r"[a-zà-ú0-9]{3,}", s.lower())}

def jac(a, b):
    return len(a & b) / len(a | b) if a and b else 0.0

cfm, cbody = parse(os.path.join(os.environ["EF_SIM_CAND"], "SKILL.md"))
cname = cfm.get("name", "")
def score(fm, body):
    s = 0.2 * jac(toks(cname.replace("-", " ")), toks(fm.get("name", "").replace("-", " ")))
    s += 0.5 * jac(toks(cfm.get("description", "")), toks(fm.get("description", "")))
    s += 0.3 * jac(toks(cbody), toks(body))
    if cfm.get("domain") and fm.get("domain") and cfm["domain"] != fm["domain"]:
        s *= 0.5
    return s

best = None
for root in filter(None, os.environ["EF_SIM_ROOTS"].split("\n")):
    if not os.path.isdir(root):
        continue
    for d in sorted(os.listdir(root)):
        p = os.path.join(root, d, "SKILL.md")
        if not os.path.isfile(p):
            continue
        fm, body = parse(p)
        sc = score(fm, body)
        if fm.get("name", d) == cname:
            sc = max(sc, 0.85)
        if best is None or sc > best[0]:
            best = (sc, fm.get("name", d), fm.get("version", "1.0.0"), p)
if best:
    print(f"BEST\t{best[0]:.2f}\t{best[1]}\t{best[2]}\t{best[3]}")
else:
    print("NONE")
for root in filter(None, os.environ["EF_SIM_PACKS"].split("\n")):
    p = os.path.join(root, cname, "SKILL.md")
    if os.path.isfile(p):
        print(f"COLLISION\t{cname}\t{p}")
PY
