#Requires -Version 7
# generalize-skill: deterministic generalization scan (counts only, never values).
# PowerShell 7 twin of generalize-skill.sh: identical logic (embedded Python 3), GNU-style arguments.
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
if (-not $pyPath) { [Console]::Error.WriteLine('generalize-skill requires Python 3.'); exit 1 }
$python = [pscustomobject]@{ Source = $pyPath }
$mode = ''; $dir = ''; $report = ''
for ($i = 0; $i -lt $args.Count; $i++) {
    switch ($args[$i]) {
        '--apply' { $mode = 'apply' }
        '--check' { $mode = 'check' }
        '--dir' { $i++; $dir = $args[$i] }
        '--report' { $i++; $report = $args[$i] }
        { $_ -in '-h', '--help' } { Write-Output 'Usage: generalize-skill.ps1 (--apply|--check) --dir <path> [--report <file>]'; exit 0 }
        default { [Console]::Error.WriteLine("Unknown option: $($args[$i])"); exit 2 }
    }
}
if (-not $mode -or -not $dir -or -not (Test-Path -LiteralPath $dir -PathType Container)) { [Console]::Error.WriteLine('Usage: generalize-skill.ps1 (--apply|--check) --dir <path> [--report <file>]'); exit 2 }
$env:EF_GEN_MODE = $mode
$env:EF_GEN_DIR = (Resolve-Path -LiteralPath $dir).Path
$env:EF_GEN_REPORT = $report
$env:EF_GEN_MASKED = '0'
$pyArgs = @()
$code = @'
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
'@

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ef-' + [Guid]::NewGuid().ToString('N') + '.py')
try {
    [IO.File]::WriteAllText($tmp, $code, (New-Object System.Text.UTF8Encoding($false)))
    & $python.Source $tmp @pyArgs
    exit $LASTEXITCODE
}
finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
