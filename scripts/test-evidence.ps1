#Requires -Version 7
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$harness = Join-Path $PSScriptRoot '../repo-template/.agents/skills/harness-cycle/scripts'
$verify = Join-Path $PSScriptRoot '../tools/verify-envelope.ps1'
$repo = Join-Path ([IO.Path]::GetTempPath()) ('ef-evidence-' + [Guid]::NewGuid().ToString('N'))
$runtime = Join-Path $repo '.agent-pack/.runtime'
$status = Join-Path $runtime 'test-status.json'
$value = Join-Path $repo 'value.txt'
$extra = Join-Path $repo 'extra.txt'
$remove = Join-Path $repo 'remove.txt'

function Assert-Evidence([string]$Scenario, [int]$VerifyCode, [int]$CommitCode) {
    $result = & $verify -Repo $repo 2>&1
    if ($LASTEXITCODE -ne $VerifyCode) { throw "$Scenario verifier expected $VerifyCode, got $LASTEXITCODE ($result)" }
    $result = & "$harness/run-implementor.ps1" -Repo $repo -CardId AB-601 -CommitGate2 -Paths value.txt -CommitMessage 'AB-601 validation' 2>&1
    if ($LASTEXITCODE -ne $CommitCode) { throw "$Scenario commit expected $CommitCode, got $LASTEXITCODE ($result)" }
    $committed = (git -C $repo rev-parse HEAD) -ne $originalHead
    if ($committed -ne ($CommitCode -eq 0)) { throw "$Scenario unexpected HEAD" }
    Write-Host "PASS $Scenario"
}

try {
    git init -q -b feat/AB-601 $repo
    git -C $repo config user.name Test
    git -C $repo config user.email test@example.com
    git -C $repo config commit.gpgsign false
    [IO.File]::WriteAllText((Join-Path $repo '.gitignore'), ".agent-pack/`n")
    [IO.File]::WriteAllText($value, 'old')
    [IO.File]::WriteAllText($remove, 'content')
    git -C $repo add .
    git -C $repo commit -q -m fixture
    if ($LASTEXITCODE -ne 0) { throw 'Cannot initialize fixture' }
    $originalHead = git -C $repo rev-parse HEAD
    New-Item -Path $runtime -ItemType Directory -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $runtime 'session-state.json'), '{"card":"AB-601"}')
    [IO.File]::WriteAllLines((Join-Path $runtime 'TASK_SPEC.md'), @(
        '<!-- ef:paths:begin -->', 'value.txt', 'extra.txt', 'remove.txt', '<!-- ef:paths:end -->'
    ))
    [IO.File]::WriteAllText($value, 'ok')
    & "$harness/run-tester.ps1" -Repo $repo -CardId AB-601 -Phase validate -TestCommand "if ((Get-Content value.txt -Raw) -ne 'ok') { exit 1 }"
    if ($LASTEXITCODE -ne 0) { throw 'Tester failed to create real evidence' }
    $good = [IO.File]::ReadAllText($status)
    foreach ($field in 'cardId', 'secretScan') {
        $data = $good | ConvertFrom-Json -AsHashtable
        $data.Remove($field)
        [IO.File]::WriteAllText($status, ($data | ConvertTo-Json -Depth 10))
        if ($field -eq 'cardId') { Assert-Evidence 'missing cardId' 14 4 }
        else { Assert-Evidence 'missing secretScan' 13 4 }
    }
    [IO.File]::WriteAllText($status, $good)
    [IO.File]::WriteAllText($value, 'broken')
    Assert-Evidence 'stale tracked file' 14 4
    [IO.File]::WriteAllText($value, 'ok')
    [IO.File]::WriteAllText($extra, 'new')
    Assert-Evidence 'new untracked file' 14 4
    Remove-Item -LiteralPath $extra
    Remove-Item -LiteralPath $remove
    Assert-Evidence 'deleted tracked file' 14 4
    [IO.File]::WriteAllText($remove, 'content')
    Assert-Evidence 'valid tested content' 0 0

    git -C $repo mv -- value.txt extra.txt
    if ($LASTEXITCODE) { throw 'git mv failed' }
    & "$harness/run-tester.ps1" -Repo $repo -CardId AB-601 -TestCommand "if (!(Test-Path extra.txt)) { exit 1 }"
    if ($LASTEXITCODE) { throw 'Rename validation failed' }
    & "$harness/run-implementor.ps1" -Repo $repo -CardId AB-601 -CommitGate2 -Paths value.txt,extra.txt -CommitMessage 'Authorized rename'
    if ($LASTEXITCODE -or (git -C $repo status --porcelain)) { throw 'Authorized rename was not committed cleanly' }
    Write-Host 'PASS authorized rename commit'
} finally {
    if ((Test-Path -LiteralPath $repo) -and (Resolve-Path -LiteralPath $repo).Path -eq $repo) {
        Remove-Item -LiteralPath $repo -Recurse -Force
    }
}
