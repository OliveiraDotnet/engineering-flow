#Requires -Version 7
# Circuit breaker tests (SpecGuard 6.3.0), PowerShell twin: D-01..D-06, D-08, D-12, G-01 against the .ps1 tools.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PackRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$Tools = Join-Path $PackRoot 'repo-template/.agents/tools'
$Session = Join-Path $Tools 'session-state.ps1'
$Verify = Join-Path $Tools 'verify-envelope.ps1'
$Temp = Join-Path ([IO.Path]::GetTempPath()) ("ef-breakers-ps-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $Temp | Out-Null
$script:passed = 0
function Fail([string]$m) { throw "FALHOU: $m" }
function Pass([string]$m) { $script:passed++; Write-Host "PASSOU: $m" }
function RunPs([string]$script, [string[]]$a) {
    $out = & pwsh -NoProfile -File $script @a 2>&1
    return [pscustomobject]@{ Rc = $LASTEXITCODE; Out = ($out | Out-String) }
}
function Sess([string[]]$a) { RunPs $Session $a }
function MkRepo([string]$name, [string]$branch, [string]$card) {
    $r = Join-Path $Temp $name
    New-Item -ItemType Directory -Path $r | Out-Null
    & git -C $r init -q -b main
    & git -C $r config user.email ci@example.com
    & git -C $r config user.name CI
    [IO.File]::WriteAllText((Join-Path $r '.gitignore'), ".agent-pack/`n")
    [IO.File]::WriteAllText((Join-Path $r 'value.txt'), "0`n")
    & git -C $r add -A; & git -C $r commit -q -m initial
    & git -C $r checkout -q -b $branch
    New-Item -ItemType Directory -Path (Join-Path $r '.agent-pack/.runtime') -Force | Out-Null
    $x = Sess @('init', '-Card', $card, '-Tier', '2', '-Repo', $r)
    if ($x.Rc -ne 0) { Fail "init $name rc=$($x.Rc): $($x.Out)" }
    return $r
}
function WriteSpec([string]$r, [string]$budget = '') {
    $t = "# Spec`n`n<!-- ef:paths:begin -->`n- value.txt`n<!-- ef:paths:end -->`n"
    if ($budget) { $t += "`n<!-- ef:budget:begin -->`n$budget`n<!-- ef:budget:end -->`n" }
    [IO.File]::WriteAllText((Join-Path $r '.agent-pack/.runtime/TASK_SPEC.md'), $t)
}
function WriteStatus([string]$r, [string]$card) {
    $x = RunPs (Join-Path $Tools '../skills/harness-cycle/scripts/run-tester.ps1') @('-Repo', $r, '-CardId', $card, '-TestCommand', 'exit 0')
    if ($x.Rc) { Fail "tester failed: $($x.Out)" }
}
function State([string]$r) { Get-Content -Raw -LiteralPath (Join-Path $r '.agent-pack/.runtime/session-state.json') | ConvertFrom-Json }
function Eq($a, $b, [string]$m) { if ("$a" -ne "$b") { Fail "$m (got '$a', want '$b')" } }

try {
    # D-01
    $r1 = MkRepo 'd01' 'feat/AB-1-x' 'AB-1'
    (Sess @('delegate', '-Parent', 'root', '-Role', 'Implementor', '-Repo', $r1)).Rc | ForEach-Object { Eq $_ 0 'D-01 d1' }
    (Sess @('delegate', '-Parent', 'd1', '-Role', 'Tester', '-Repo', $r1)).Rc | ForEach-Object { Eq $_ 0 'D-01 d2' }
    (Sess @('delegate', '-Parent', 'd2', '-Role', 'sub-tester', '-Repo', $r1)).Rc | ForEach-Object { Eq $_ 0 'D-01 d3' }
    Eq (@((State $r1).delegations | ForEach-Object { $_.depth }) -join ',') '1,2,3' 'D-01 depths'
    Pass 'D-01 delegate cria nos com depth 1,2,3'

    # D-02
    $x = Sess @('delegate', '-Parent', 'd3', '-Role', 'too-deep', '-Repo', $r1)
    Eq $x.Rc 15 'D-02 exit'
    if ($x.Out -notmatch 'DEPTH_EXCEEDED') { Fail 'D-02 message' }
    Eq @((State $r1).delegations).Count 3 'D-02 node count'
    Eq (State $r1).status 'DEPTH_EXCEEDED' 'D-02 status'
    Pass 'D-02 quarto nivel: exit 15, DEPTH_EXCEEDED, no nao criado'

    # D-03
    $r3 = MkRepo 'd03' 'feat/AB-3-x' 'AB-3'
    WriteSpec $r3 "max_depth: 2`nmax_tokens_per_cycle: 1000`nmax_children_per_node: 3"
    Sess @('delegate', '-Parent', 'root', '-Role', 'Implementor', '-Repo', $r3) | Out-Null
    Sess @('delegate', '-Parent', 'd1', '-Role', 'Tester', '-Repo', $r3) | Out-Null
    Eq (Sess @('delegate', '-Parent', 'd2', '-Role', 'x', '-Repo', $r3)).Rc 15 'D-03 max_depth=2'
    WriteSpec $r3 'max_depth: 6'
    Eq (Sess @('delegate', '-Parent', 'root', '-Role', 'y', '-Repo', $r3)).Rc 2 'D-03 max_depth=6 refused'
    Pass 'D-03 max_depth=2 respeitado (15); 6 recusado (2)'

    # D-04
    $r4 = MkRepo 'd04' 'feat/AB-4-x' 'AB-4'
    WriteSpec $r4 "max_depth: 3`nmax_tokens_per_cycle: 100000"
    Sess @('delegate', '-Parent', 'root', '-Role', 'Implementor', '-Repo', $r4) | Out-Null
    Sess @('delegate', '-Parent', 'd1', '-Role', 'Tester', '-Repo', $r4) | Out-Null
    Sess @('spend', '-Delegation', 'd1', '-TokensIn', '100', '-TokensOut', '50', '-Repo', $r4) | Out-Null
    Sess @('spend', '-Delegation', 'd1', '-TokensIn', '10', '-TokensOut', '5', '-Repo', $r4) | Out-Null
    Sess @('spend', '-Delegation', 'd2', '-TokensIn', '20', '-TokensOut', '15', '-Source', 'estimated', '-Repo', $r4) | Out-Null
    $s = State $r4
    Eq "$($s.delegations[0].tokensIn)/$($s.delegations[0].tokensOut)/$($s.tokensUsed)" '110/55/200' 'D-04 totals'
    Pass 'D-04 spend acumula por no e total'

    # D-05
    $r5 = MkRepo 'd05' 'feat/AB-5-x' 'AB-5'
    WriteSpec $r5 "max_depth: 3`nmax_tokens_per_cycle: 300"
    Sess @('delegate', '-Parent', 'root', '-Role', 'Implementor', '-Repo', $r5) | Out-Null
    Sess @('spend', '-Delegation', 'd1', '-TokensIn', '100', '-TokensOut', '100', '-Repo', $r5) | Out-Null
    $x = Sess @('spend', '-Delegation', 'd1', '-TokensIn', '100', '-TokensOut', '1', '-Repo', $r5)
    Eq $x.Rc 16 'D-05 exit'
    if ($x.Out -notmatch 'BUDGET_EXCEEDED') { Fail 'D-05 message' }
    Eq (State $r5).status 'BUDGET_EXCEEDED' 'D-05 status'
    Pass 'D-05 estouro de tokens: exit 16, BUDGET_EXCEEDED'

    # D-06
    WriteStatus $r1 'AB-1'; WriteSpec $r1
    $x = RunPs $Verify @('-Repo', $r1); Eq $x.Rc 15 'D-06 verify 15'
    if ($x.Out -notmatch 'ENVELOPE_VIOLATION \[15\]') { Fail 'D-06 msg 15' }
    WriteStatus $r5 'AB-5'; WriteSpec $r5 "max_depth: 3`nmax_tokens_per_cycle: 300"
    $x = RunPs $Verify @('-Repo', $r5); Eq $x.Rc 16 'D-06 verify 16'
    if ($x.Out -notmatch 'ENVELOPE_VIOLATION \[16\]') { Fail 'D-06 msg 16' }
    Pass 'D-06 verify-envelope: exit 15 e 16'

    # D-07 (subset)
    $r7 = MkRepo 'd07' 'feat/AB-7-x' 'AB-7'; WriteSpec $r7; WriteStatus $r7 'AB-7'
    $x = RunPs $Verify @('-Repo', $r7); Eq $x.Rc 0 'D-07 ok'
    if ($x.Out -notmatch 'ENVELOPE_OK:.*depth_max=0/3 \| tokens=0/UNMETERED') { Fail "D-07 summary: $($x.Out)" }
    & git -C $r7 checkout -q main
    Eq (RunPs $Verify @('-Repo', $r7)).Rc 10 'D-07 protected branch'
    Pass 'D-07 ENVELOPE_OK com depth_max/tokens; exit 10 intacto'

    # D-12
    Eq (Sess @('close', '-Repo', $r5)).Rc 0 'D-12 close'
    $line = (Get-Content -LiteralPath (Join-Path $r5 '.agent-pack/.runtime/metrics.jsonl') | Select-Object -Last 1)
    foreach ($k in '"max_depth_reached":1', '"tokens_total":301', '"breaker":"BUDGET_EXCEEDED"') { if ($line -notmatch [regex]::Escape($k)) { Fail "D-12 $k in $line" } }
    Pass 'D-12 close grava max_depth_reached, tokens_total, breaker'

    # G-01
    $rg = MkRepo 'g01' 'feat/AB-20-x' 'AB-20'
    Eq (Sess @('update', '-Gate', 'gate1', '-Repo', $rg)).Rc 2 'G-01 sem approvedBy'
    Sess @('update', '-Gate', 'gate1', '-ApprovedBy', 'Aprovador Teste', '-Repo', $rg) | Out-Null
    Sess @('update', '-Gate', 'gate2', '-ApprovedBy', 'Aprovador Teste', '-Repo', $rg) | Out-Null
    $g = (State $rg).gates
    Eq $g.gate1.approvedBy 'Aprovador Teste' 'G-01 approvedBy'
    if (-not $g.gate2.approvedAt -or -not $g.gate2.head) { Fail 'G-01 approvedAt/head' }
    Pass 'G-01 gates gravados'

    Write-Host "test-circuit-breakers.ps1: passou=$script:passed falhou=0"
}
finally {
    if ($Temp -and (Test-Path -LiteralPath $Temp) -and $Temp -like '*ef-breakers-ps-*') { Remove-Item -LiteralPath $Temp -Recurse -Force }
}
