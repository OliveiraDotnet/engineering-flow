#Requires -Version 7
$ErrorActionPreference = 'Stop'
$Tester = Join-Path $PSScriptRoot '../repo-template/.agents/skills/harness-cycle/scripts/run-tester.ps1'
$Repo = Join-Path ([IO.Path]::GetTempPath()) ('sg-r0-' + [guid]::NewGuid().ToString('N'))
$Log = Join-Path $Repo '.agent-pack/evidencias/AB-801/r0-red.log'
function Test-Red([string]$Command, [int]$Expected) {
    $result = & pwsh -NoProfile -File $Tester -Repo $Repo -CardId AB-801 -DemandType Bug -Phase r0-red -TestCommand $Command -Harness '' -HarnessCommand '' 2>&1
    if ($LASTEXITCODE -ne $Expected -or (Test-Path -LiteralPath $Log) -ne ($Expected -eq 0)) {
        throw "Unexpected R0 result for $Command (expected $Expected, got $LASTEXITCODE). $result"
    }
}
New-Item -ItemType Directory -Path $Repo | Out-Null
try {
    Test-Red './sg_demo_missing_command.exe' 2
    Test-Red "Write-Output 'R0-FAIL: AB-801'; exit 1" 0
    Test-Red "Write-Output 'No tests found'; exit 1" 2
    Test-Red "Write-Output 'R0-FAIL: AB-801'; exit 0" 2
    Test-Red "Write-Output 'R0-FAIL: AB-801'; exit 2" 2
    Test-Red "Write-Output 'R0-FAIL: AB-8010'; exit 1" 2
    Test-Red "Write-Output 'error: R0-FAIL: AB-801'; exit 1" 2
    Write-Output 'R0-RED passed (7 cases)'
} finally {
    if ((Resolve-Path -LiteralPath $Repo).Path -eq $Repo -and (Split-Path $Repo -Leaf) -match '^sg-r0-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $Repo -Recurse -Force
    }
}
