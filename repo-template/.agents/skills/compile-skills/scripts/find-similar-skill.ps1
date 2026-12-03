#Requires -Version 7
# find-similar-skill: token-overlap similarity against existing Skills.
# PowerShell 7 twin of find-similar-skill.sh: identical logic (embedded Python 3), GNU-style arguments.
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
if (-not $pyPath) { [Console]::Error.WriteLine('find-similar-skill requires Python 3.'); exit 1 }
$python = [pscustomobject]@{ Source = $pyPath }
$cand = ''; $roots = @(); $packs = @()
for ($i = 0; $i -lt $args.Count; $i++) {
    switch ($args[$i]) {
        '--candidate' { $i++; $cand = $args[$i] }
        '--skills-root' { $i++; $roots += $args[$i] }
        '--pack-root' { $i++; $packs += $args[$i] }
        { $_ -in '-h', '--help' } { Write-Output 'Usage: find-similar-skill.ps1 --candidate <dir> --skills-root <dir> [--pack-root <dir>]'; exit 0 }
        default { [Console]::Error.WriteLine("Unknown option: $($args[$i])"); exit 2 }
    }
}
if (-not $cand -or -not (Test-Path -LiteralPath (Join-Path $cand 'SKILL.md'))) { [Console]::Error.WriteLine('Usage: find-similar-skill.ps1 --candidate <dir> --skills-root <dir>'); exit 2 }
$env:EF_SIM_CAND = $cand
$env:EF_SIM_ROOTS = ($roots -join "`n")
$env:EF_SIM_PACKS = ($packs -join "`n")
$pyArgs = @()
$code = @'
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
'@

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ef-' + [Guid]::NewGuid().ToString('N') + '.py')
try {
    [IO.File]::WriteAllText($tmp, $code, (New-Object System.Text.UTF8Encoding($false)))
    & $python.Source $tmp @pyArgs
    exit $LASTEXITCODE
}
finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
