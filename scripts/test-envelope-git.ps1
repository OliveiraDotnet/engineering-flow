#Requires -Version 7
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$verifier = Join-Path $PSScriptRoot '../tools/verify-envelope.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('ef-envelope-git-' + [Guid]::NewGuid().ToString('N'))
$repo = Join-Path $root 'repo'
$spec = Join-Path $root 'TASK_SPEC.md'

function Assert-Envelope([int]$Expected, [string]$Scenario, [string[]]$Paths) {
    [IO.File]::WriteAllLines($spec, @('<!-- ef:paths:begin -->') + $Paths + '<!-- ef:paths:end -->')
    $result = & $verifier -Repo $repo -TaskSpec $spec -SkipEvidenceCheck 2>&1
    if ($LASTEXITCODE -ne $Expected) { throw "$Scenario expected $Expected, got $LASTEXITCODE ($result)" }
    Write-Host "PASS $Scenario"
}

try {
    git init -q -b main $repo
    $src = 'origem antiga.txt'
    $dst = 'novo arquivo.txt'
    [IO.File]::WriteAllText((Join-Path $repo $src), 'content')
    Assert-Envelope 10 'unborn protected' $src
    git -C $repo switch -q -c feat/AB-601
    Assert-Envelope 0 'unborn feature' $src

    git -C $repo add -- $src
    git -C $repo -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m fixture
    git -C $repo mv -- $src $dst
    if ($LASTEXITCODE -ne 0) { throw 'Cannot prepare rename fixture' }
    Assert-Envelope 11 'unauthorized source' $dst
    Assert-Envelope 11 'unauthorized destination' $src
    Assert-Envelope 0 'both authorized' @($src, $dst)
    git -C $repo switch -q --detach
    Assert-Envelope 10 'detached' @($src, $dst)
} finally {
    if ((Test-Path -LiteralPath $root) -and (Resolve-Path -LiteralPath $root).Path -eq $root) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
