#Requires -Version 7
# compile-skills: validated cycle -> versioned Skill in staging (human review required).
# PowerShell 7 twin of compile-skills.sh: identical logic (embedded Python 3), GNU-style arguments.
$ErrorActionPreference = 'Stop'
$env:PYTHONUTF8 = '1'
function Get-EfPython {
    foreach ($name in @('python3', 'python', 'py')) {
        $cmds = @(Get-Command $name -ErrorAction SilentlyContinue)
        foreach ($c in $cmds) {
            $src = $c.Source
            if (-not $src -or -not (Test-Path -LiteralPath $src)) { continue }
            $item = Get-Item -LiteralPath $src -ErrorAction SilentlyContinue
            if (-not $item -or $item.Length -le 0) { continue }
            if ($src -match '[\\/]WindowsApps[\\/]') { continue }
            & $src -c "import sys; raise SystemExit(0 if sys.version_info[0] >= 3 else 1)" 2>$null
            if ($LASTEXITCODE -eq 0) { return $src }
        }
    }
    return $null
}
$pyPath = Get-EfPython
if (-not $pyPath) { [Console]::Error.WriteLine('compile-skills requires Python 3.'); exit 1 }
$python = [pscustomobject]@{ Source = $pyPath }
$env:EF_CS_SCRIPT_DIR = $PSScriptRoot
$env:EF_CS_PS = '1'
$pyArgs = @($args)
$code = @'
import argparse, difflib, hashlib, json, os, re, shutil, subprocess, sys

SD = os.environ["EF_CS_SCRIPT_DIR"]
PS = os.environ.get("EF_CS_PS") == "1"
def runner(path_sh):
    """Command prefix for a sibling script: bash on POSIX, pwsh on Windows (.ps1 twin)."""
    return ["pwsh", "-NoProfile", "-File", path_sh[:-3] + ".ps1"] if PS else ["bash", path_sh]
GENERALIZE = os.path.join(SD, "generalize-skill.sh")
SIMILAR = os.path.join(SD, "find-similar-skill.sh")
PACK_SKILLS = os.path.abspath(os.path.join(SD, "..", ".."))           # .../.agents/skills
TOOLS = os.path.abspath(os.path.join(SD, "..", "..", "..", "tools"))  # .../.agents/tools

USAGE = """Usage:
  compile-skills.sh eligibility [--repo <p>] [--card <id>]
  compile-skills.sh collect     [--repo <p>] [--card <id>]
  compile-skills.sh generalize  [--repo <p>] [--card <id>]
  compile-skills.sh package     [--repo <p>] [--card <id>] --name <skill> --domain <d> [--description <t>] [--input <t>] [--bump patch|minor|major] [--decision new|version] [--skills-repo <p>]
  compile-skills.sh diff        [--repo <p>] [--card <id>]
  compile-skills.sh promote     [--repo <p>] [--card <id>] --name <skill> --approved-by <name> --review-ref <REVIEW.md> [--skills-repo <p>]
  compile-skills.sh query       [--domain <d>] [--text <terms>] [--skills-repo <p>] [--repo <p>]

Exit codes: 0 ok | 2 usage/refused | 3 NOT_ELIGIBLE | 4 GENERALIZATION_BLOCKED | 5 NAME_COLLISION |
            6 NEEDS_HUMAN_CHOICE | 7 BLOCKED_BY_DECISION | 8 STAGING_CHANGED
Skills repository: --skills-repo, EF_SKILLS_REPO or AGENTS.md line '- Repositório de Skills: <path>'.
"""

def die(code, msg):
    sys.stderr.write(msg + "\n")
    sys.exit(code)

if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
    sys.stdout.write(USAGE)
    sys.exit(0 if len(sys.argv) >= 2 else 2)
cmd = sys.argv[1]
if cmd not in ("eligibility", "collect", "generalize", "package", "diff", "promote", "query"):
    die(2, f"Unknown command: {cmd}\n{USAGE}")
ap = argparse.ArgumentParser(add_help=False)
for o in ("--repo", "--card", "--name", "--domain", "--description", "--input", "--bump", "--decision",
          "--skills-repo", "--approved-by", "--review-ref", "--text"):
    ap.add_argument(o)
args, unknown = ap.parse_known_args(sys.argv[2:])
if unknown:
    die(2, f"Unknown option(s): {' '.join(unknown)}\n{USAGE}")

def git_root(p):
    r = subprocess.run(["git", "-C", p, "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else os.path.abspath(p)

REPO = git_root(args.repo or ".")
RUNTIME = os.path.join(REPO, ".agent-pack", ".runtime")

def load_json(p):
    try:
        with open(p, encoding="utf-8-sig") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return None

def skills_repo():
    cand = args.skills_repo or os.environ.get("EF_SKILLS_REPO", "")
    if not cand:
        agents = os.path.join(REPO, "AGENTS.md")
        if os.path.isfile(agents):
            for line in open(agents, encoding="utf-8-sig"):
                m = re.match(r"^\s*-\s*Reposit[oó]rio de Skills\s*:\s*(.+?)\s*$", line.rstrip("\r\n"))
                if m:
                    v = m.group(1).strip().strip("`")
                    if v and not v.startswith(("[", "<")) and "..." not in v:
                        cand = v
                        break
    return os.path.abspath(cand) if cand else ""

def frontmatter(path):
    text = open(path, encoding="utf-8-sig").read()
    fm = {}
    m = re.match(r"---\r?\n(.*?)\r?\n---", text, re.S)
    if m:
        for line in m.group(1).splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                fm[k.strip()] = v.strip()
    return fm

def sha_dir(d):
    h = hashlib.sha256()
    for base, dirs, files in os.walk(d):
        dirs.sort()
        for f in sorted(files):
            p = os.path.join(base, f)
            h.update(os.path.relpath(p, d).replace(os.sep, "/").encode())
            h.update(open(p, "rb").read().replace(b"\r\n", b"\n"))
    return h.hexdigest()

def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)

def current_card():
    if args.card:
        return args.card
    ss = load_json(os.path.join(RUNTIME, "session-state.json"))
    if ss and ss.get("card"):
        return str(ss["card"])
    ts = load_json(os.path.join(RUNTIME, "test-status.json"))
    if ts and ts.get("cardId"):
        return str(ts["cardId"])
    die(2, "Card id not found: pass --card or run inside an active session.")

def staging(card):
    return os.path.join(REPO, ".agent-pack", "skills-staging", card)

# ---------------------------------------------------------------- eligibility
def eligibility(card):
    why = []
    ss = load_json(os.path.join(RUNTIME, "session-state.json"))
    if ss is None:
        why.append("session-state.json ausente")
    else:
        gates = ss.get("gates") or {}
        for g in ("gate1", "gate2"):
            if not (gates.get(g) or {}).get("approvedBy"):
                why.append(f"{g} sem registro de aprovação (session-state update --gate {g} --approved-by)")
        if str(ss.get("card", "")) != card:
            why.append("card do session-state diferente do card pedido")
    ts = load_json(os.path.join(RUNTIME, "test-status.json"))
    if ts is None:
        why.append("test-status.json ausente")
    else:
        if ts.get("passed") is not True:
            why.append("test-status.json passed != true")
        sscan = str((ts.get("secretScan") or {}).get("status", ""))
        if sscan != "clean" or str(ts.get("reason", "")) == "SECRET_IN_LOG":
            why.append("secretScan não está clean / SECRET_IN_LOG")
        if str(ts.get("cardId", "")) != card:
            why.append("test-status.json de outro card")
    ev = os.path.join(REPO, ".agent-pack", "evidencias", card, "EVIDENCIA.md")
    if not os.path.isfile(ev):
        why.append("EVIDENCIA.md ausente")
    else:
        statuses = []
        for line in open(ev, encoding="utf-8-sig"):
            if line.lstrip().startswith("|"):
                cells = [c.strip().strip("*`").lower() for c in line.strip().strip("|").split("|")]
                for c in cells[::-1]:
                    if c in ("verificado", "falhou", "pendente", "não verificado", "nao verificado"):
                        statuses.append(c)
                        break
        if not statuses:
            why.append("tabela de evidência sem critérios")
        elif any(s != "verificado" for s in statuses):
            why.append(f"Gate de 100% não atingido ({sum(1 for s in statuses if s != 'verificado')} critério(s) não verificado)")
    ve = os.path.join(TOOLS, "verify-envelope.sh")
    if os.path.isfile(ve):
        r = subprocess.run(runner(ve) + ["--repo", REPO], capture_output=True, text=True)
        if r.returncode != 0:
            why.append(f"verify-envelope saiu {r.returncode}")
    return why

def need_eligible(card):
    why = eligibility(card)
    if why:
        die(3, "NOT_ELIGIBLE: " + "; ".join(why))

# ---------------------------------------------------------------- commands
if cmd == "eligibility":
    card = current_card()
    need_eligible(card)
    print(f"ELIGIBLE: card={card}")
    sys.exit(0)

if cmd == "collect":
    card = current_card()
    need_eligible(card)
    st = staging(card)
    src = os.path.join(st, "sources")
    shutil.rmtree(src, ignore_errors=True)
    os.makedirs(src)
    wanted = [
        (os.path.join(RUNTIME, "TASK_SPEC.md"), "TASK_SPEC.md"),
        (os.path.join(REPO, ".agent-pack", "evidencias", card, "EVIDENCIA.md"), "EVIDENCIA.md"),
        (os.path.join(RUNTIME, "NEXT_PROMPT.md"), "NEXT_PROMPT.md"),
    ]
    plan = os.path.join(REPO, "Planejamento")
    for base, dirs, files in os.walk(plan):
        if card.lower() in os.path.basename(base).lower():
            for f in ("demanda.md", "plano.md", "relatorio-implementacao.md", "conferencia-trivial.md"):
                if f in files:
                    wanted.append((os.path.join(base, f), "planejamento-" + f))
    copied, skipped = [], []
    for p, name in wanted:
        if os.path.isfile(p) and os.path.getsize(p) <= 512 * 1024:
            shutil.copyfile(p, os.path.join(src, name))
            copied.append(name)
    evdir = os.path.join(REPO, ".agent-pack", "evidencias", card)
    if os.path.isdir(evdir):
        skipped += [f for f in sorted(os.listdir(evdir)) if f != "EVIDENCIA.md"]
    ss = load_json(os.path.join(RUNTIME, "session-state.json")) or {}
    skipped += [f"dead-end: {len(ss.get('deadEnds', []))} item(ns) (histórico do card)"] if ss.get("deadEnds") else []
    rep = ["# collect-report", "", f"Card: {card}", "", "## Passou no Gate 1/2 (copiado, somente texto)", ""]
    rep += [f"- {n}" for n in copied] or ["- (nada)"]
    rep += ["", "## Descartado (não copiado; fica só no histórico do card)", ""]
    rep += [f"- {n}" for n in skipped] or ["- (nada)"]
    write(os.path.join(st, "collect-report.md"), "\n".join(rep) + "\n")
    print(f"collect: card={card} copied={len(copied)} discarded={len(skipped)} staging={st}")
    sys.exit(0)

if cmd == "generalize":
    card = current_card()
    st = staging(card)
    src = os.path.join(st, "sources")
    if not os.path.isdir(src):
        die(2, "Run collect first.")
    gen = os.path.join(st, "generalized")
    shutil.rmtree(gen, ignore_errors=True)
    shutil.copytree(src, gen)
    r = subprocess.run(runner(GENERALIZE) + ["--apply", "--dir", gen, "--report", os.path.join(st, "generalization-report.md")])
    sys.exit(r.returncode)

def bump(version, kind):
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)$", version or "")
    a, b, c = (int(x) for x in m.groups()) if m else (1, 0, 0)
    if kind == "major": return f"{a+1}.0.0"
    if kind == "patch": return f"{a}.{b}.{c+1}"
    return f"{a}.{b+1}.0"

def package_diff(old_dir, new_dir):
    out = []
    names = set()
    for d in (old_dir, new_dir):
        if d and os.path.isdir(d):
            for base, _, files in os.walk(d):
                for f in files:
                    names.add(os.path.relpath(os.path.join(base, f), d))
    for n in sorted(names):
        a = os.path.join(old_dir, n) if old_dir else ""
        b = os.path.join(new_dir, n)
        al = open(a, encoding="utf-8").read().splitlines(True) if a and os.path.isfile(a) else []
        bl = open(b, encoding="utf-8").read().splitlines(True) if os.path.isfile(b) else []
        out += list(difflib.unified_diff(al, bl, f"a/{n}", f"b/{n}"))
    return "".join(out)

if cmd == "package":
    card = current_card()
    st = staging(card)
    gen = os.path.join(st, "generalized")
    if not os.path.isdir(gen):
        die(2, "Run generalize first.")
    if subprocess.run(runner(GENERALIZE) + ["--check", "--dir", gen], capture_output=True).returncode != 0:
        die(4, "GENERALIZATION_BLOCKED: resíduo na generalização; refaça o generalize.")
    name = (args.name or "").strip()
    if not re.match(r"^[a-z0-9]+(-[a-z0-9]+)*$", name) or len(name) >= 64:
        die(2, "--name must be lowercase-hyphen and shorter than 64 characters.")
    domain = (args.domain or "geral").strip()
    desc = args.description or f"Use quando o procedimento validado '{name}' (domínio {domain}) se repetir; não use para tarefa única."
    req_input = args.input or "Card com Gate 1 aprovado e critérios de aceite definidos"
    repo_skills = skills_repo()
    # collision with managed pack skills
    if os.path.isfile(os.path.join(PACK_SKILLS, name, "SKILL.md")):
        die(5, f"NAME_COLLISION: '{name}' é uma skill gerenciada do pack; renomeie. Nada foi alterado.")
    pkg = os.path.join(st, name)
    shutil.rmtree(pkg, ignore_errors=True)
    os.makedirs(pkg)

    def sec(title, lines):
        return f"## {title}\n\n" + ("\n".join(lines) if lines else "_(completar na revisão humana)_") + "\n\n"
    spec = open(os.path.join(gen, "TASK_SPEC.md"), encoding="utf-8").read() if os.path.isfile(os.path.join(gen, "TASK_SPEC.md")) else ""
    ev = open(os.path.join(gen, "EVIDENCIA.md"), encoding="utf-8").read() if os.path.isfile(os.path.join(gen, "EVIDENCIA.md")) else ""
    goal = []
    m = re.search(r"(?im)^#+\s*(objetivo|goal)[^\n]*\n(.*?)(?=^#|\Z)", spec, re.S | re.M)
    if m:
        goal = [l for l in m.group(2).strip().splitlines() if l.strip()][:8]
    crit = [l.strip() for l in spec.splitlines() if re.match(r"^\s*[-*]\s+(\[.\]\s+)?\*{0,2}(CA|C|S|D|R)[-\d]", l)][:20]
    checks = []
    for l in ev.splitlines():
        if l.lstrip().startswith("|") and "verificado" in l.lower():
            cells = [c.strip() for c in l.strip().strip("|").split("|")]
            if len(cells) >= 3:
                checks.append(f"- [ ] {cells[0]}: {cells[1]}" if cells[0] else f"- [ ] {cells[1]}")
    body = ("# " + name + "\n\n"
            "Leia o contrato comum em docs/engineering-flow/workflow.md do repositório quando aplicável. Plano, aprovação humana, testes aprovados e evidência são requisitos do fluxo; autorização existente persiste. SpecGuard 6 execution gate: sem Gate 1 aprovado, não execute.\n\n"
            + sec("Gatilho", [desc])
            + sec("Pré-condições", ["- Gate 1 aprovado com critérios de aceite observáveis.", "- Escopo declarado em ef:paths."])
            + sec("Passos que alteram decisões", [f"- {g}" for g in goal])
            + sec("Checklist de teste", checks[:20])
            + sec("Critérios de pronto", crit)
            + sec("Anti-padrões", ["- Não copie dado de cliente, segredo ou identificador real para este procedimento."]))
    version, status = "1.0.0", "NEW"
    best = None
    tmpc = os.path.join(st, ".candidate")
    shutil.rmtree(tmpc, ignore_errors=True)
    os.makedirs(os.path.join(tmpc, name))
    write(os.path.join(tmpc, name, "SKILL.md"), f"---\nname: {name}\ndescription: {desc}\ndomain: {domain}\nversion: 1.0.0\nsource: compile-skills\ninput: {req_input}\n---\n\n{body}")
    cmdline = runner(SIMILAR) + ["--candidate", os.path.join(tmpc, name), "--pack-root", PACK_SKILLS]
    if repo_skills and os.path.isdir(repo_skills):
        cmdline += ["--skills-root", repo_skills]
    sim = subprocess.run(cmdline, capture_output=True, text=True)
    for line in sim.stdout.splitlines():
        if line.startswith("BEST"):
            _, sc, bname, bver, bpath = line.split("\t")
            best = (float(sc), bname, bver, bpath)
        if line.startswith("COLLISION"):
            die(5, f"NAME_COLLISION: '{name}' colide com skill do pack; renomeie.")
    old_dir = None
    rep = ["# similarity-report", ""]
    if best:
        rep.append(f"- Melhor correspondência no repositório de Skills: {best[1]} (versão {best[2]}), score {best[0]:.2f}")
    else:
        rep.append("- Nenhuma Skill existente para comparar (score 0.00).")
    if best and best[0] >= 0.85:
        status = "NEW_VERSION"
        if best[1] != name:
            name_old = best[1]
            die(5, f"NAME_COLLISION: similar a '{name_old}' (>= 0.85); use --name {name_old} para gerar nova versão dela.")
        version = bump(best[2], args.bump or "minor")
        old_dir = os.path.dirname(best[3])
    elif best and best[0] >= 0.60:
        if args.decision not in ("new", "version"):
            rep += ["", f"Status: NEEDS_HUMAN_CHOICE (0.60 <= score < 0.85). Rode de novo com --decision new|version."]
            write(os.path.join(st, "similarity-report.md"), "\n".join(rep) + "\n")
            shutil.rmtree(tmpc, ignore_errors=True)
            shutil.rmtree(pkg, ignore_errors=True)
            print("NEEDS_HUMAN_CHOICE")
            sys.exit(6)
        if args.decision == "version":
            if best[1] != name:
                die(5, f"Com --decision version use --name {best[1]}.")
            status, version, old_dir = "NEW_VERSION", bump(best[2], args.bump or "minor"), os.path.dirname(best[3])
        else:
            if os.path.isdir(os.path.join(repo_skills or "/nonexistent", name)):
                die(5, f"NAME_COLLISION: já existe '{name}' no repositório de Skills; use --decision version.")
    shutil.rmtree(tmpc, ignore_errors=True)
    write(os.path.join(pkg, "SKILL.md"), f"---\nname: {name}\ndescription: {desc}\ndomain: {domain}\nversion: {version}\nsource: compile-skills\ninput: {req_input}\n---\n\n{body}")
    if old_dir:
        prev = os.path.join(old_dir, "CHANGELOG.md")
        prev_text = open(prev, encoding="utf-8").read() if os.path.isfile(prev) else f"# CHANGELOG — {name}\n"
        write(os.path.join(pkg, "CHANGELOG.md"), prev_text.rstrip("\n") + f"\n\n## {version}\n\n- Gerado por compile-skills a partir de ciclo validado (card <ID>); revisão humana obrigatória.\n")
    else:
        write(os.path.join(pkg, "CHANGELOG.md"), f"# CHANGELOG — {name}\n\n## {version}\n\n- Versão inicial gerada por compile-skills (revisão humana obrigatória).\n")
    diff = package_diff(old_dir, pkg)
    write(os.path.join(st, "proposed.diff"), diff)
    rep += ["", f"Status: {status}", f"Versão proposta: {version}"]
    write(os.path.join(st, "similarity-report.md"), "\n".join(rep) + "\n")
    h = sha_dir(pkg)
    write(os.path.join(st, ".staging-hash"), h + "\n")
    parts = []
    for f in ("collect-report.md", "generalization-report.md", "similarity-report.md"):
        p = os.path.join(st, f)
        parts.append(f"## {f}\n\n" + (open(p, encoding="utf-8").read() if os.path.isfile(p) else "(ausente)\n"))
    rc = os.path.join(SD, "..", "references", "review-checklist.md")
    checklist = open(rc, encoding="utf-8").read() if os.path.isfile(rc) else ""
    write(os.path.join(st, "REVIEW.md"), f"# REVIEW — {name} {version}\n\nstaging-hash: {h}\nstatus: {status}\n\nResumo: skill `{name}` (domínio {domain}) derivada de ciclo validado.\n\n" + "\n".join(parts) + f"\n## proposed.diff\n\n```diff\n{diff}```\n\n## Roteiro de revisão\n\n{checklist}\n")
    print(f"package: name={name} version={version} status={status} hash={h[:12]} staging={st}")
    sys.exit(0)

if cmd == "diff":
    card = current_card()
    p = os.path.join(staging(card), "proposed.diff")
    if not os.path.isfile(p):
        die(2, "Run package first.")
    sys.stdout.write(open(p, encoding="utf-8").read())
    sys.exit(0)

if cmd == "promote":
    card = current_card()
    if not args.approved_by or not args.review_ref or not args.name:
        die(2, "promote requires --name, --approved-by and --review-ref. Nothing moved.")
    st = staging(card)
    pkg = os.path.join(st, args.name)
    if not os.path.isfile(os.path.join(pkg, "SKILL.md")):
        die(2, "Package not found in staging; run package first.")
    target = skills_repo()
    if not target:
        print("BLOCKED_BY_DECISION: repositório de Skills não configurado (EF_SKILLS_REPO ou AGENTS.md). Nada foi movido.")
        sys.exit(7)
    if not os.path.isdir(target):
        die(7, "BLOCKED_BY_DECISION: o caminho do repositório de Skills não existe. Nada foi movido.")
    if not os.path.isfile(args.review_ref):
        die(2, "--review-ref file not found. Nothing moved.")
    if subprocess.run(runner(GENERALIZE) + ["--check", "--dir", pkg], capture_output=True).returncode != 0:
        die(2, "GENERALIZATION_BLOCKED: resíduo no pacote; promote recusado. Nada foi movido.")
    h_now = sha_dir(pkg)
    h_saved = open(os.path.join(st, ".staging-hash"), encoding="utf-8").read().strip() if os.path.isfile(os.path.join(st, ".staging-hash")) else ""
    if h_now != h_saved or f"staging-hash: {h_now}" not in open(args.review_ref, encoding="utf-8").read():
        die(8, "STAGING_CHANGED: o staging mudou depois do diff/REVIEW; gere de novo e revise. Nada foi movido.")
    dest = os.path.join(target, args.name)
    shutil.rmtree(dest, ignore_errors=True)
    shutil.copytree(pkg, dest)
    with open(os.path.join(st, "PROMOTED.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(f"approvedBy: {args.approved_by}\nreview: {os.path.basename(args.review_ref)}\nhash: {h_now}\n")
    gi = None
    for cand in (os.path.join(SD, "..", "..", "..", "..", "..", "tools", "generate-skills-index.sh"),
                 os.path.join(os.environ.get("EF_PACK_ROOT", "/nonexistent"), "tools", "generate-skills-index.sh")):
        if os.path.isfile(cand):
            gi = cand
            break
    if gi:
        subprocess.run(runner(gi) + ["--skills-root", target, "--output", os.path.join(target, "SKILLS-INDEX.md")], capture_output=True)
        idx = "regenerado"
    else:
        idx = "pendente (rode tools/generate-skills-index.sh --skills-root <repo>)"
    print(f"promote: {args.name} copiado para {dest} (NÃO commitado; commit é do Implementor após ok humano). Índice: {idx}")
    sys.exit(0)

if cmd == "query":
    target = skills_repo()
    if not target or not os.path.isdir(target):
        print("BLOCKED_BY_DECISION: repositório de Skills não configurado.")
        sys.exit(7)
    terms = set(re.findall(r"[a-zà-ú0-9]{3,}", (args.text or "").lower()))
    found = 0
    for d in sorted(os.listdir(target)):
        p = os.path.join(target, d, "SKILL.md")
        if not os.path.isfile(p):
            continue
        fm = frontmatter(p)
        if args.domain and fm.get("domain", "") != args.domain:
            continue
        hay = (fm.get("name", "") + " " + fm.get("description", "")).lower()
        if terms and not any(t in hay for t in terms):
            continue
        print(f"{fm.get('name', d)}\t{fm.get('version', '?')}\t{fm.get('domain', '')}\t{fm.get('description', '')}")
        found += 1
    if not found:
        print("(nenhuma skill compatível)")
    sys.exit(0)
'@

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ef-' + [Guid]::NewGuid().ToString('N') + '.py')
try {
    [IO.File]::WriteAllText($tmp, $code, (New-Object System.Text.UTF8Encoding($false)))
    & $python.Source $tmp @pyArgs
    exit $LASTEXITCODE
}
finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
