#Requires -Version 7
# compile-skills tests (SpecGuard 6.3.0), PowerShell twin: S-01..S-14 against the .ps1 scripts.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PackRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$SkillDir = Join-Path $PackRoot 'repo-template/.agents/skills/compile-skills'
$CS = Join-Path $SkillDir 'scripts/compile-skills.ps1'
$Gen = Join-Path $SkillDir 'scripts/generalize-skill.ps1'
$Session = Join-Path $PackRoot 'repo-template/.agents/tools/session-state.ps1'
$Fix = Join-Path $PackRoot 'tests/fixtures/skills-compiler'
. (Join-Path $PackRoot 'repo-template/.agents/skills/harness-cycle/scripts/ef-secrets.ps1')
$Temp = Join-Path ([IO.Path]::GetTempPath()) ("ef-cs-ps-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $Temp | Out-Null
Remove-Item Env:EF_SKILLS_REPO, Env:EF_SKILLS_DENYLIST_FILE -ErrorAction SilentlyContinue
$script:passed = 0
function Fail([string]$m) { throw "FALHOU: $m" }
function Pass([string]$m) { $script:passed++; Write-Host "PASSOU: $m" }
function RunPs([string]$script, [string[]]$a) {
    $out = & pwsh -NoProfile -File $script @a 2>&1 | Out-String
    return [pscustomobject]@{ Rc = $LASTEXITCODE; Out = $out }
}
function Cs([string[]]$a) { RunPs $CS $a }
function Expect([int]$want, [string]$label, $res) { if ($res.Rc -ne $want) { Fail "${label}: expected exit $want, got $($res.Rc): $($res.Out)" } }
function Utf8([string]$p, [string]$t) { [IO.File]::WriteAllText($p, $t, [Text.UTF8Encoding]::new($false)) }

function MkCycle([string]$name, [string]$evidence = '', [string]$mode = '') {
    if (-not $evidence) { $evidence = Join-Path $Fix 'cycle-eligible/EVIDENCIA.md' }
    $r = Join-Path $Temp $name
    New-Item -ItemType Directory -Path $r | Out-Null
    & git -C $r init -q -b main
    & git -C $r config user.email ci@example.com
    & git -C $r config user.name CI
    Utf8 (Join-Path $r '.gitignore') ".agent-pack/`nPlanejamento/`n"
    Utf8 (Join-Path $r 'value.txt') "0`n"
    & git -C $r add -A; & git -C $r commit -q -m initial
    & git -C $r checkout -q -b feat/AB-100-desconto
    $rt = Join-Path $r '.agent-pack/.runtime'; $evd = Join-Path $r '.agent-pack/evidencias/AB-100'
    New-Item -ItemType Directory -Path $rt, $evd -Force | Out-Null
    Copy-Item (Join-Path $Fix 'cycle-eligible/TASK_SPEC.md') (Join-Path $rt 'TASK_SPEC.md')
    Copy-Item $evidence (Join-Path $evd 'EVIDENCIA.md')
    Utf8 (Join-Path $evd 'test-output.log') "log line`n"
    Utf8 (Join-Path $evd 'screenshot.png') 'PNG'
    Utf8 (Join-Path $rt 'NEXT_PROMPT.md') "PROMPT PARA: Tester`n"
    RunPs $Session @('init', '-Card', 'AB-100', '-Tier', '2', '-Repo', $r) | Out-Null
    RunPs $Session @('update', '-Gate', 'gate1', '-ApprovedBy', 'Aprovador Teste', '-Repo', $r) | Out-Null
    if ($mode -ne 'no-gate2') { RunPs $Session @('update', '-Gate', 'gate2', '-ApprovedBy', 'Aprovador Teste', '-Repo', $r) | Out-Null }
    $st = switch ($mode) {
        'failed' { '{"cardId":"AB-100","passed":false,"secretScan":{"status":"clean"}}' }
        'dirty-scan' { '{"cardId":"AB-100","passed":true,"reason":"SECRET_IN_LOG","secretScan":{"status":"findings"}}' }
        default { '{"cardId":"AB-100","passed":true,"secretScan":{"status":"clean"}}' }
    }
    Utf8 (Join-Path $rt 'test-status.json') "$st`n"
    $pl = Join-Path $r 'Planejamento/2026/12/02-12-2026-AB-100-desconto'
    New-Item -ItemType Directory -Path $pl -Force | Out-Null
    Utf8 (Join-Path $pl 'plano.md') "# Plano`nPassos do plano sintético.`n"
    # 6.3.2+: verify-envelope exige snapshot do conteúdo testado em test-status.json.
    $statusPath = Join-Path $rt 'test-status.json'
    $status = Get-Content -Raw -LiteralPath $statusPath | ConvertFrom-Json
    $status | Add-Member -NotePropertyName snapshot -NotePropertyValue (Get-EfSnapshot $r) -Force
    Utf8 $statusPath (($status | ConvertTo-Json -Compress) + "`n")
    return $r
}

try {
    # S-01
    if (-not (Test-Path (Join-Path $SkillDir 'SKILL.md'))) { Fail 'S-01 SKILL.md' }
    if ((Get-Content -Raw (Join-Path $SkillDir 'SKILL.md')) -notmatch '(?m)^description:.*Gate 2') { Fail 'S-01 trigger' }
    $nm = @(Get-Content (Join-Path $PackRoot 'pack-manifest.txt') | Where-Object { $_ -like 'core|.agents/skills/compile-skills/*' }).Count
    if ($nm -ne 11) { Fail "S-01 manifest=$nm" }
    Pass 'S-01 SKILL.md valido; 11 linhas no manifest'

    # S-02..S-04
    foreach ($c in @(@('S-02', 'no-gate2'), @('S-03', 'failed'), @('S-04', 'dirty-scan'))) {
        $r = MkCycle $c[0] '' $c[1]
        $x = Cs @('collect', '--repo', $r, '--card', 'AB-100')
        Expect 3 $c[0] $x
        if ($x.Out -notmatch 'NOT_ELIGIBLE') { Fail "$($c[0]) message" }
        if (Test-Path (Join-Path $r '.agent-pack/skills-staging')) { Fail "$($c[0]) staging not empty" }
    }
    Pass 'S-02..S-04 NOT_ELIGIBLE (exit 3), staging vazio'

    # S-06 / S-07
    $r6 = MkCycle 'S-06'
    $x = Cs @('eligibility', '--repo', $r6, '--card', 'AB-100'); Expect 0 'S-06' $x
    if ($x.Out -notmatch 'ELIGIBLE: card=AB-100') { Fail 'S-06 output' }
    Pass 'S-06 ciclo elegivel (exit 0)'
    $r7 = MkCycle 'S-07'
    Expect 0 'S-07' (Cs @('collect', '--repo', $r7, '--card', 'AB-100'))
    $src = Join-Path $r7 '.agent-pack/skills-staging/AB-100/sources'
    $names = [string[]](Get-ChildItem $src | ForEach-Object Name); [Array]::Sort($names, [StringComparer]::Ordinal); $listing = $names -join ' '
    if ($listing -ne 'EVIDENCIA.md NEXT_PROMPT.md TASK_SPEC.md planejamento-plano.md') { Fail "S-07 listing: $listing" }
    Pass 'S-07 collect: 4 fontes de texto; logs e prints descartados'

    # S-08..S-10
    $r8 = MkCycle 'S-08' (Join-Path $Fix 'cycle-with-pii/EVIDENCIA.md')
    $tok = 'gh' + 'p_' + ('x' * 36)
    Add-Content -LiteralPath (Join-Path $r8 '.agent-pack/evidencias/AB-100/EVIDENCIA.md') -Value "`nToken de teste: $tok`nCliente ClienteAlfa e card AB-100 e AB-2045."
    $deny = Join-Path $Temp 'denylist.txt'; Utf8 $deny "ClienteAlfa`n"
    Expect 0 'S-08 collect' (Cs @('collect', '--repo', $r8, '--card', 'AB-100'))
    $env:EF_SKILLS_DENYLIST_FILE = $deny
    Expect 0 'S-08 generalize' (Cs @('generalize', '--repo', $r8, '--card', 'AB-100'))
    Remove-Item Env:EF_SKILLS_DENYLIST_FILE
    $st8 = Join-Path $r8 '.agent-pack/skills-staging/AB-100'
    $all = (Get-ChildItem (Join-Path $st8 'generalized') -Recurse -File | ForEach-Object { Get-Content -Raw $_.FullName }) -join "`n"
    $all += Get-Content -Raw (Join-Path $st8 'generalization-report.md')
    foreach ($v in '000.000.000-00', '00.000.000/0000-00', 'fulano@example.invalid', '(11) 90000-0000', '192.0.2.10', 'senha-falsa', 'srv-teste', $tok, 'ClienteAlfa') {
        if ($all.Contains($v)) { Fail "S-08/09/10 value survived: $v" }
    }
    $rep = Get-Content -Raw (Join-Path $st8 'generalization-report.md')
    foreach ($k in 'cpf: [1-9]', 'cnpj: [1-9]', 'email: [1-9]', 'telefone: [1-9]', 'Resultado: LIMPO') { if ($rep -notmatch $k) { Fail "S-08 report $k" } }
    if ($all -match 'AB-\d+') { Fail 'S-10 AB number survived' }
    if ($all -notmatch 'AB-<ID>') { Fail 'S-10 AB-<ID> missing' }
    Pass 'S-08..S-10 PII, segredos, denylist e AB-<numero> generalizados; relatorio limpo'

    # S-12 / S-11
    Expect 0 'S-12' (Cs @('package', '--repo', $r8, '--card', 'AB-100', '--name', 'desconto-pedido', '--domain', 'dotnet'))
    $pk = Join-Path $st8 'desconto-pedido/SKILL.md'
    $pkt = Get-Content -Raw $pk
    foreach ($k in '(?m)^name: desconto-pedido$', '(?m)^description: ', '(?m)^domain: dotnet$', '(?m)^version: \d+\.\d+\.\d+$') { if ($pkt -notmatch $k) { Fail "S-12 frontmatter $k" } }
    Expect 2 'S-12bad' (Cs @('package', '--repo', $r8, '--card', 'AB-100', '--name', 'Nome Invalido', '--domain', 'dotnet'))
    Pass 'S-12 pacote com frontmatter valido; nome invalido recusado (exit 2)'
    Add-Content -LiteralPath $pk -Value "`nResiduo 000.000.000-00"
    Expect 4 'S-11 check' (RunPs $Gen @('--check', '--dir', (Join-Path $st8 'desconto-pedido')))
    $skr = Join-Path $Temp 'skills-repo-11'; New-Item -ItemType Directory $skr | Out-Null; & git -C $skr init -q
    Expect 2 'S-11 promote' (Cs @('promote', '--repo', $r8, '--card', 'AB-100', '--name', 'desconto-pedido', '--approved-by', 'Aprovador Teste', '--review-ref', (Join-Path $st8 'REVIEW.md'), '--skills-repo', $skr))
    if (Test-Path (Join-Path $skr 'desconto-pedido')) { Fail 'S-11 promoted despite residue' }
    Pass 'S-11 residuo: generalize exit 4, promote recusa (exit 2)'

    # S-13
    $r13 = MkCycle 'S-13'; $sk13 = Join-Path $Temp 'skills-13'; New-Item -ItemType Directory $sk13 | Out-Null; & git -C $sk13 init -q
    Cs @('collect', '--repo', $r13, '--card', 'AB-100') | Out-Null; Cs @('generalize', '--repo', $r13, '--card', 'AB-100') | Out-Null
    Expect 0 'S-13' (Cs @('package', '--repo', $r13, '--card', 'AB-100', '--name', 'novo-procedimento', '--domain', 'dotnet', '--skills-repo', $sk13))
    if ((Get-Content -Raw (Join-Path $r13 '.agent-pack/skills-staging/AB-100/novo-procedimento/SKILL.md')) -notmatch '(?m)^version: 1\.0\.0$') { Fail 'S-13 version' }
    Pass 'S-13 repositorio vazio => 1.0.0'

    # S-14
    $r14 = MkCycle 'S-14'; $sk14 = Join-Path $Temp 'skills-14'; New-Item -ItemType Directory $sk14 | Out-Null; & git -C $sk14 init -q
    Copy-Item -Recurse (Join-Path $Fix 'existing-skills/similar-skill') (Join-Path $sk14 'similar-skill')
    Cs @('collect', '--repo', $r14, '--card', 'AB-100') | Out-Null; Cs @('generalize', '--repo', $r14, '--card', 'AB-100') | Out-Null
    Expect 0 'S-14' (Cs @('package', '--repo', $r14, '--card', 'AB-100', '--name', 'similar-skill', '--domain', 'dotnet', '--skills-repo', $sk14))
    $st14 = Join-Path $r14 '.agent-pack/skills-staging/AB-100'
    if ((Get-Content -Raw (Join-Path $st14 'similar-skill/SKILL.md')) -notmatch '(?m)^version: 1\.1\.0$') { Fail 'S-14 version' }
    if ((Get-Item (Join-Path $st14 'proposed.diff')).Length -le 0) { Fail 'S-14 diff' }
    Pass 'S-14 skill parecida: 1.0.0 -> 1.1.0 com proposed.diff'

    Write-Host "test-compile-skills.ps1: passou=$script:passed falhou=0"
}
finally {
    if ($Temp -and (Test-Path -LiteralPath $Temp) -and $Temp -like '*ef-cs-ps-*') { Remove-Item -LiteralPath $Temp -Recurse -Force }
}
