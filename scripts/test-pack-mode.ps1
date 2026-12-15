#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$installer = Join-Path $PSScriptRoot 'install-agent-pack.ps1'
$updater = Join-Path $PSScriptRoot 'update-agent-pack.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('sg-mode-' + [guid]::NewGuid().ToString('N'))
$packFiles = @('.agents/tools/verify-envelope.ps1', 'docs/ai/project-map.md', 'docs/engineering-flow/workflow.md', 'prompts/13-tester-harness.md')
$runtimeFiles = @('.agent-pack/.runtime/task.lock', '.agent-pack/evidencias/test.log', '.ai-memory.toml')

function Assert-Ignored([string]$Repo, [string]$File, [bool]$Expected) {
    git -C $Repo check-ignore -q --no-index -- $File
    if ($LASTEXITCODE -notin 0, 1 -or ($LASTEXITCODE -eq 0) -ne $Expected) {
        throw "Expected ignored=$Expected for $File in $Repo"
    }
}

function Invoke-Pack([string]$Script, [string[]]$Arguments, [switch]$ShouldFail) {
    $log = & pwsh -NoProfile -NonInteractive -File $Script @Arguments 2>&1
    if (($LASTEXITCODE -ne 0) -ne $ShouldFail.IsPresent) {
        throw "Unexpected result for $Script $Arguments (exit $LASTEXITCODE): $($log -join [Environment]::NewLine)"
    }
}

try {
    New-Item -ItemType Directory -Path $root | Out-Null
    foreach ($mode in 'local', 'versioned') {
        $repo = Join-Path $root $mode
        git init -q -b main $repo
        if ($LASTEXITCODE) { throw 'Fixture init failed' }
        Invoke-Pack $installer @('-RepoPath', $repo, '-Profile', 'core', '-PackMode', $mode)
        $localOnly = $mode -eq 'local'
        foreach ($f in $packFiles) {
            if (!(Test-Path -LiteralPath (Join-Path $repo $f) -PathType Leaf)) { throw "Missing $f" }
            Assert-Ignored $repo $f $localOnly
        }
        foreach ($f in $runtimeFiles) { Assert-Ignored $repo $f $true }
        Assert-Ignored $repo 'AGENTS.md' $false
        Assert-Ignored $repo '.agent-pack/state.txt' $localOnly
        if ((Test-Path -LiteralPath "$repo/.agent-pack/state.txt") -eq $localOnly) { throw "Unexpected state for $mode" }
        if (!(Test-Path -LiteralPath "$repo/AGENTS.md")) { throw 'Missing AGENTS.md' }
        Write-Host "PASS install $mode"
    }

    $repo = Join-Path $root 'conflict'
    git init -q -b main $repo
    if ($LASTEXITCODE) { throw 'Fixture init failed' }
    [IO.File]::WriteAllText("$repo/AGENTS.md", 'Project guidance')
    [IO.File]::WriteAllText("$repo/AGENTS.md.agent-pack.new", 'Pending review')
    Invoke-Pack $installer @('-RepoPath', $repo, '-Profile', 'core', '-PackMode', 'versioned')
    if ((Test-Path "$repo/.agent-pack/state.txt") -or
        [IO.File]::ReadAllText("$repo/AGENTS.md.agent-pack.new") -ne 'Pending review') {
        throw 'Conflicting installation recorded state or overwrote pending review'
    }
    Write-Host 'PASS conflicting installation preserves pending review without recording state'

    # Simulate an existing tracked pack with custom rules, CRLF and no trailing newline.
    $repo = Join-Path $root 'versioned'
    $ignore = Join-Path $repo '.gitignore'
    $agents = Join-Path $repo 'AGENTS.md'
    $patterns = @('# Project rules', 'local-only/', '*.agent-pack.new', '*.agent-pack.backup-*',
        '.agent-pack/*', '!.agent-pack/state.txt', '.ai-memory.toml', '.engineering-flow-evidence/',
        '.grok/', '.claude/', 'Planejamento/', 'planejamento/')
    [IO.File]::WriteAllText($ignore, ($patterns -join "`r`n"))
    [IO.File]::AppendAllText($agents, "`nProject-owned guidance.`n")
    git -C $repo add -- .gitignore AGENTS.md .agent-pack/state.txt .agents docs/ai docs/engineering-flow prompts
    if ($LASTEXITCODE) { throw 'Unable to stage versioned pack in fixture' }
    $beforeIgnore = (Get-FileHash $ignore).Hash
    $beforeAgents = (Get-FileHash $agents).Hash
    $beforeIndex = git -C $repo write-tree
    $resolver = Join-Path $PSScriptRoot 'protect-engineering-flow-files.ps1'
    $detected = & $resolver -RepoPath $repo -ResolveMode -CheckOnly
    if ($detected -ne 'versioned') { throw 'Tracked pack not detected' }
    $updateArgs = @('-RepoPath', $repo, '-Apply', '-Confirm:$false', '-KeepLocal', 'guidance.agents')
    Invoke-Pack $updater ($updateArgs + @('-PackMode', 'versioned'))
    if ($beforeIgnore -ne (Get-FileHash $ignore).Hash -or $beforeAgents -ne (Get-FileHash $agents).Hash) {
        throw 'Update changed project .gitignore or AGENTS.md'
    }
    Write-Host 'PASS update preserves project policy byte-for-byte'

    $beforeState = (Get-FileHash "$repo/.agent-pack/state.txt").Hash
    Invoke-Pack $updater ($updateArgs + @('-PackMode', 'local')) -ShouldFail
    if ($beforeState -ne (Get-FileHash "$repo/.agent-pack/state.txt").Hash -or
        $beforeIgnore -ne (Get-FileHash $ignore).Hash -or $beforeAgents -ne (Get-FileHash $agents).Hash -or
        $beforeIndex -ne (git -C $repo write-tree)) { throw 'Conversion changed project files or index' }
    Write-Host 'PASS local mode refused for tracked pack'
} finally {
    if ((Test-Path -LiteralPath $root) -and (Resolve-Path -LiteralPath $root).Path -eq $root -and
        (Split-Path $root -Leaf) -match '^sg-mode-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
