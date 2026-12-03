#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('init', 'update', 'show', 'close', 'delegate', 'spend')]
    [string]$Command,
    [string]$Card = '',
    [ValidateSet('', '0', '1', '2')]
    [string]$Tier = '',
    [string]$Branch = '',
    [string]$Phase = '',
    [string]$Role = '',
    [int]$Attempt = -1,
    [string[]]$Criteria = @(),
    [string[]]$Decisions = @(),
    [string]$CriterionId = '',
    [ValidateSet('', 'pending', 'verified_red', 'verified', 'failed', 'blocked')]
    [string]$CriterionStatus = '',
    [string]$CriterionArtifact = '',
    [string]$DeadEnd = '',
    [string]$NextAction = '',
    [string[]]$FilesTouched = @(),
    [switch]$IncrementBlocked,
    [switch]$IncrementEnvelopeViolation,
    [switch]$ReworkPostGate2,
    [switch]$KeepState,
    [switch]$KeepRuntime,
    [switch]$Json,
    [ValidateSet('', 'gate1', 'gate2')]
    [string]$Gate = '',
    [string]$ApprovedBy = '',
    [int]$MaxDepth = 0,
    [string]$DecisionRef = '',
    [long]$TokenBudget = -1,
    [string]$Parent = '',
    [string]$Delegation = '',
    [string]$HarnessName = '',
    [string]$Model = '',
    [long]$TokensIn = 0,
    [long]$TokensOut = 0,
    [ValidateSet('reported', 'estimated', 'declared')]
    [string]$Source = 'reported',
    [string]$Repo = '.'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Utf8NoBom = [Text.UTF8Encoding]::new($false)

$RepoRoot = (& git -C $Repo rev-parse --show-toplevel 2>$null)
if ($LASTEXITCODE -ne 0 -or -not $RepoRoot) {
    $RepoRoot = (Resolve-Path -LiteralPath $Repo).Path
}
else {
    $RepoRoot = $RepoRoot.Trim()
}

$RuntimeDir = Join-Path $RepoRoot '.agent-pack/.runtime'
$StateFile = Join-Path $RuntimeDir 'session-state.json'
$MetricsFile = Join-Path $RuntimeDir 'metrics.jsonl'

function Get-GitValue([string[]]$GitArgs, [string]$Fallback) {
    $val = (& git -C $RepoRoot @GitArgs 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $val) { return $Fallback }
    return ($val -join '').Trim()
}

function Read-State {
    if (-not (Test-Path -LiteralPath $StateFile -PathType Leaf)) { return $null }
    return ([IO.File]::ReadAllText($StateFile, $Utf8NoBom) | ConvertFrom-Json)
}

function Write-State([object]$State) {
    New-Item -ItemType Directory -Path $RuntimeDir -Force | Out-Null
    $jsonText = ($State | ConvertTo-Json -Depth 6) + "`n"
    [IO.File]::WriteAllText($StateFile, $jsonText, $Utf8NoBom)
}

function Split-ListItems([string[]]$Items) {
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($item in $Items) {
        if (-not $item) { continue }
        foreach ($part in ($item -split ',')) {
            $trimmed = $part.Trim()
            if ($trimmed -and -not $out.Contains($trimmed)) { $out.Add($trimmed) | Out-Null }
        }
    }
    return @($out.ToArray())
}

function Clear-TransientRuntime {
    $removed = 0
    foreach ($name in @('TASK_SPEC.md', 'test-status.json', 'NEXT_PROMPT.md')) {
        $p = Join-Path $RuntimeDir $name
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            Remove-Item -LiteralPath $p -Force
            $removed++
        }
    }
    if (Test-Path -LiteralPath $RuntimeDir -PathType Container) {
        foreach ($pattern in @('implementor-prompt-*.md', 'tester-prompt-*.md')) {
            foreach ($f in @(Get-ChildItem -LiteralPath $RuntimeDir -Filter $pattern -File -ErrorAction SilentlyContinue)) {
                Remove-Item -LiteralPath $f.FullName -Force
                $removed++
            }
        }
    }
    return $removed
}


# ---- 6.3.0 circuit breakers: depth (exit 15) and token budget (exit 16) ----
function Set-Field([object]$Obj, [string]$Name, [object]$Value) {
    if (@($Obj.PSObject.Properties | ForEach-Object Name) -contains $Name) { $Obj.$Name = $Value }
    else { $Obj | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}

function Initialize-BreakerFields([object]$State) {
    $defaults = [ordered]@{
        depth = 0; maxDepth = 3; maxChildren = 3; tokenBudget = $null; tokensUsed = 0
        tokenSource = 'declared'; status = 'ACTIVE'; delegations = @(); gates = [pscustomobject]@{}
    }
    foreach ($k in $defaults.Keys) {
        if (-not ($State.PSObject.Properties.Name -contains $k)) { $State | Add-Member -NotePropertyName $k -NotePropertyValue $defaults[$k] }
    }
    return $State
}

function Get-SpecBudget {
    $path = Join-Path $RuntimeDir 'TASK_SPEC.md'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    $text = [IO.File]::ReadAllText($path, $Utf8NoBom)
    $b = $text.IndexOf('<!-- ef:budget:begin -->')
    $e = $text.IndexOf('<!-- ef:budget:end -->')
    if ($b -lt 0 -or $e -le $b) { return $null }
    $out = @{}
    foreach ($line in ($text.Substring($b, $e - $b) -split "`r?`n")) {
        if ($line.Contains(':') -and -not $line.TrimStart().StartsWith('<!--')) {
            $kv = $line.Split(':', 2)
            $out[$kv[0].Trim()] = $kv[1].Trim()
        }
    }
    return $out
}

function Set-SpecBudget([object]$State) {
    $spec = Get-SpecBudget
    if ($null -eq $spec) { return }
    try {
        if ($spec.ContainsKey('max_depth')) {
            $md = [int]$spec['max_depth']
            if ($md -lt 1 -or ($md -gt 5 -and -not $spec.ContainsKey('decision_ref'))) {
                [Console]::Error.WriteLine('ef:budget max_depth must be 1-5 (above 5 needs decision_ref)'); exit 2
            }
            $State.maxDepth = $md
        }
        if ($spec.ContainsKey('max_tokens_per_cycle')) { $State.tokenBudget = [long]$spec['max_tokens_per_cycle'] }
        if ($spec.ContainsKey('max_children_per_node')) { $State.maxChildren = [int]$spec['max_children_per_node'] }
    }
    catch { [Console]::Error.WriteLine('ef:budget values must be integers'); exit 2 }
}

$NowUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
$CurrentHead = Get-GitValue @('rev-parse', '--short', 'HEAD') 'none'
$CurrentBranch = Get-GitValue @('rev-parse', '--abbrev-ref', 'HEAD') 'unknown'

switch ($Command) {
    'init' {
        if (-not $Card) { [Console]::Error.WriteLine('init requires -Card <id>'); exit 2 }
        $tierNum = if ($Tier) { [int]$Tier } else { 1 }
        $branchVal = if ($Branch) { $Branch } else { $CurrentBranch }
        $roleVal = if ($Role) { $Role } else { 'Engenheiro-Chefe' }
        $phaseVal = if ($Phase) { $Phase } else { 'triagem' }
        $criteriaList = @()
        foreach ($cid in (Split-ListItems $Criteria)) {
            $criteriaList += [ordered]@{
                id       = $cid
                status   = 'pending'
                artifact = $null
            }
        }
        $state = [ordered]@{
            schemaVersion      = '6.0'
            card               = $Card
            tier               = $tierNum
            branch             = $branchVal
            phase              = $phaseVal
            activeRole         = $roleVal
            headCommit         = $CurrentHead
            attempt            = if ($Attempt -ge 0) { $Attempt } else { 0 }
            criteria           = $criteriaList
            decisionsInScope   = @(Split-ListItems $Decisions)
            deadEnds           = @()
            filesTouched       = @(Split-ListItems $FilesTouched)
            blockedDecisions   = 0
            envelopeViolations = 0
            nextAction         = $NextAction
            createdAt          = $NowUtc
            updatedAt          = $NowUtc
        }
        $state['depth'] = 0; $state['maxDepth'] = 3; $state['maxChildren'] = 3; $state['tokenBudget'] = $null
        $state['tokensUsed'] = 0; $state['tokenSource'] = 'declared'; $state['status'] = 'ACTIVE'
        $state['delegations'] = @(); $state['gates'] = [pscustomobject]@{}
        Write-State $state
        Write-Output "Session state initialized: $StateFile (card=$Card, tier=$tierNum, role=$roleVal)"
        exit 0
    }
    'update' {
        $state = Read-State
        if ($null -eq $state) { [Console]::Error.WriteLine("No session state found at $StateFile. Run 'init' first."); exit 3 }

        if ($Tier) { $state.tier = [int]$Tier }
        if ($Branch) { $state.branch = $Branch }
        if ($Phase) { $state.phase = $Phase }
        if ($Role) { $state.activeRole = $Role }
        if ($Attempt -ge 0) { $state.attempt = $Attempt }
        if ($NextAction) { $state.nextAction = $NextAction }
        if ($IncrementBlocked) { $state.blockedDecisions = ([int]$state.blockedDecisions) + 1 }
        if ($IncrementEnvelopeViolation) { $state.envelopeViolations = ([int]$state.envelopeViolations) + 1 }

        $newDecisions = @(Split-ListItems $Decisions)
        if ($newDecisions.Count -gt 0) {
            $existing = [System.Collections.Generic.List[string]]::new()
            foreach ($d in @($state.decisionsInScope)) { if ($d) { $existing.Add([string]$d) } }
            foreach ($d in $newDecisions) { if (-not $existing.Contains($d)) { $existing.Add($d) } }
            $state.decisionsInScope = @($existing.ToArray())
        }

        $newFiles = @(Split-ListItems $FilesTouched)
        if ($newFiles.Count -gt 0) {
            $existingFiles = [System.Collections.Generic.List[string]]::new()
            foreach ($f in @($state.filesTouched)) { if ($f) { $existingFiles.Add([string]$f) } }
            foreach ($f in $newFiles) { if (-not $existingFiles.Contains($f)) { $existingFiles.Add($f) } }
            $state.filesTouched = @($existingFiles.ToArray())
        }

        if ($DeadEnd) {
            $trimmedDead = $DeadEnd.Trim()
            $existingDead = [System.Collections.Generic.List[string]]::new()
            foreach ($item in @($state.deadEnds)) { if ($item) { $existingDead.Add([string]$item) } }
            if ($trimmedDead -and -not $existingDead.Contains($trimmedDead)) {
                $existingDead.Add($trimmedDead)
            }
            $state.deadEnds = @($existingDead.ToArray())
        }

        if ($CriterionId) {
            $statusVal = if ($CriterionStatus) { $CriterionStatus } else { 'pending' }
            $criteriaArr = [System.Collections.Generic.List[object]]::new()
            $found = $false
            foreach ($c in @($state.criteria)) {
                if ($c.id -eq $CriterionId) {
                    $c.status = $statusVal
                    if ($CriterionArtifact) { $c.artifact = $CriterionArtifact }
                    $found = $true
                }
                $criteriaArr.Add($c)
            }
            if (-not $found) {
                $criteriaArr.Add([ordered]@{
                    id       = $CriterionId
                    status   = $statusVal
                    artifact = if ($CriterionArtifact) { $CriterionArtifact } else { $null }
                })
            }
            $state.criteria = @($criteriaArr.ToArray())
        }

        $state = Initialize-BreakerFields $state
        if ($Gate) {
            if (-not $ApprovedBy) { [Console]::Error.WriteLine('-Gate requires -ApprovedBy <name>'); exit 2 }
            Set-Field $state.gates $Gate ([pscustomobject]@{ approvedBy = $ApprovedBy; approvedAt = $NowUtc; head = $CurrentHead })
        }
        if ($MaxDepth -ne 0) {
            if ($MaxDepth -lt 1 -or ($MaxDepth -gt 5 -and -not $DecisionRef)) { [Console]::Error.WriteLine('-MaxDepth must be 1-5 (above 5 needs -DecisionRef)'); exit 2 }
            $state.maxDepth = $MaxDepth
        }
        if ($TokenBudget -ge 0) { $state.tokenBudget = $TokenBudget }
        $state.headCommit = $CurrentHead
        $state.updatedAt = $NowUtc
        Write-State $state
        Write-Output "Session state updated: card=$($state.card) phase=$($state.phase) role=$($state.activeRole) attempt=$($state.attempt)"
        exit 0
    }
    'delegate' {
        $state = Read-State
        if ($null -eq $state) { [Console]::Error.WriteLine("No session state found at $StateFile. Run 'init' first."); exit 3 }
        $state = Initialize-BreakerFields $state
        Set-SpecBudget $state
        if (-not $Parent -or -not $Role) { [Console]::Error.WriteLine('delegate requires -Parent <root|id> and -Role <name>'); exit 2 }
        $nodes = @($state.delegations)
        if ($Parent -eq 'root') { $parentDepth = 0 }
        else {
            $match = @($nodes | Where-Object { $_.id -eq $Parent })
            if ($match.Count -eq 0) { [Console]::Error.WriteLine("Unknown parent delegation: $Parent"); exit 2 }
            $parentDepth = [int]$match[0].depth
        }
        $newDepth = $parentDepth + 1
        $children = @($nodes | Where-Object { $_.parent -eq $Parent }).Count
        if ($newDepth -gt [int]$state.maxDepth -or $children -ge [int]$state.maxChildren) {
            $state.status = 'DEPTH_EXCEEDED'
            $state.updatedAt = $NowUtc
            Write-State $state
            [Console]::Error.WriteLine("DEPTH_EXCEEDED: depth $newDepth > maxDepth $($state.maxDepth) or children $children >= maxChildren $($state.maxChildren). Return to the delegator/Tech Lead; node not created.")
            exit 15
        }
        $nodeId = "d$($nodes.Count + 1)"
        $node = [pscustomobject][ordered]@{
            id = $nodeId; parent = $Parent; role = $Role; depth = $newDepth
            harness = if ($HarnessName) { $HarnessName } else { $null }
            model = if ($Model) { $Model } else { $null }
            tokensIn = 0; tokensOut = 0; source = $null; status = 'ACTIVE'; startedAt = $NowUtc
        }
        $state.delegations = @($nodes) + @($node)
        if ($newDepth -gt [int]$state.depth) { $state.depth = $newDepth }
        $state.updatedAt = $NowUtc
        Write-State $state
        Write-Output "Delegation created: id=$nodeId parent=$Parent role=$Role depth=$newDepth/$($state.maxDepth)"
        exit 0
    }
    'spend' {
        $state = Read-State
        if ($null -eq $state) { [Console]::Error.WriteLine("No session state found at $StateFile. Run 'init' first."); exit 3 }
        $state = Initialize-BreakerFields $state
        Set-SpecBudget $state
        if ($TokensIn -lt 0 -or $TokensOut -lt 0) { [Console]::Error.WriteLine('token counts must be >= 0'); exit 2 }
        $match = @(@($state.delegations) | Where-Object { $_.id -eq $Delegation })
        if ($match.Count -eq 0) { [Console]::Error.WriteLine("Unknown delegation: $Delegation"); exit 2 }
        $node = $match[0]
        $node.tokensIn = [long]$node.tokensIn + $TokensIn
        $node.tokensOut = [long]$node.tokensOut + $TokensOut
        if ($null -eq $node.source -or $node.source -eq $Source) { $node.source = $Source } else { $node.source = 'estimated' }
        $total = 0L
        foreach ($d in @($state.delegations)) { $total += [long]$d.tokensIn + [long]$d.tokensOut }
        $state.tokensUsed = $total
        $state.tokenSource = if (@($state.delegations | Where-Object { $_.source -eq 'estimated' }).Count -gt 0) { 'estimated' } else { $Source }
        $exceeded = ($null -ne $state.tokenBudget) -and ($total -gt [long]$state.tokenBudget)
        if ($exceeded) { $state.status = 'BUDGET_EXCEEDED'; $node.status = 'BUDGET_EXCEEDED' }
        $state.updatedAt = $NowUtc
        Write-State $state
        $shownBudget = if ($null -eq $state.tokenBudget) { 'UNMETERED' } else { [string]$state.tokenBudget }
        if ($exceeded) {
            [Console]::Error.WriteLine("BUDGET_EXCEEDED: tokens $total > $shownBudget. Return to the Tech Lead; cycle stopped.")
            exit 16
        }
        Write-Output "Spend recorded: delegation=$Delegation total=$total/$shownBudget source=$($state.tokenSource)"
        exit 0
    }
    'show' {
        $state = Read-State
        if ($null -eq $state) { Write-Output 'no active session-state'; exit 0 }
        if ($Json) {
            Write-Output ($state | ConvertTo-Json -Depth 6)
            exit 0
        }
        Write-Output "Session: $($state.card) | Tier $($state.tier) | Branch: $($state.branch) | HEAD: $($state.headCommit)"
        Write-Output "Phase: $($state.phase) | Active Role: $($state.activeRole) | Attempt: $($state.attempt)"
        $state = Initialize-BreakerFields $state
        $shownBudget = if ($null -eq $state.tokenBudget) { 'UNMETERED' } else { [string]$state.tokenBudget }
        Write-Output "Depth: $($state.depth)/$($state.maxDepth) | Tokens: $($state.tokensUsed)/$shownBudget | Status: $($state.status)"
        $gateNames = @($state.gates.PSObject.Properties | ForEach-Object Name | Sort-Object)
        if ($gateNames.Count -gt 0) {
            Write-Output ('Gates: ' + (($gateNames | ForEach-Object { "$_=$($state.gates.$_.approvedBy)" }) -join ', '))
        }
        if (@($state.decisionsInScope).Count -gt 0) {
            Write-Output ("Decisions in scope: " + (@($state.decisionsInScope) -join ', '))
        }
        if (@($state.criteria).Count -gt 0) {
            $critLine = (@($state.criteria) | ForEach-Object { "$($_.id)=$($_.status)" }) -join ', '
            Write-Output "Criteria: $critLine"
        }
        if (@($state.deadEnds).Count -gt 0) {
            Write-Output 'Dead ends (DO NOT REPEAT):'
            foreach ($d in @($state.deadEnds)) { Write-Output "  - $d" }
        }
        if (@($state.filesTouched).Count -gt 0) {
            Write-Output ("Files touched: " + (@($state.filesTouched) -join ', '))
        }
        if ($state.nextAction) {
            Write-Output "Next action: $($state.nextAction)"
        }
        exit 0
    }
    'close' {
        $state = Read-State
        if ($null -eq $state) { Write-Output 'no active session-state to close'; exit 0 }
        New-Item -ItemType Directory -Path $RuntimeDir -Force | Out-Null
        $metric = [ordered]@{
            date                = [DateTime]::UtcNow.ToString('yyyy-MM-dd')
            closed_at           = $NowUtc
            card                = $state.card
            tier                = $state.tier
            branch              = $state.branch
            harness_attempts    = $state.attempt
            envelope_violations = $state.envelopeViolations
            blocked_decisions   = $state.blockedDecisions
            dead_ends_count     = @($state.deadEnds).Count
            rework_post_gate2   = [bool]$ReworkPostGate2
        }
        $state = Initialize-BreakerFields $state
        $depths = @([int]$state.depth) + @(@($state.delegations) | ForEach-Object { [int]$_.depth })
        $metric['max_depth_reached'] = ($depths | Measure-Object -Maximum).Maximum
        $metric['tokens_total'] = [long]$state.tokensUsed
        $metric['breaker'] = if ($state.status -in @('DEPTH_EXCEEDED', 'BUDGET_EXCEEDED')) { [string]$state.status } else { 'none' }
        $metricLine = ($metric | ConvertTo-Json -Compress) + "`n"
        [IO.File]::AppendAllText($MetricsFile, $metricLine, $Utf8NoBom)
        if (-not $KeepState -and (Test-Path -LiteralPath $StateFile -PathType Leaf)) {
            Remove-Item -LiteralPath $StateFile -Force
        }
        $cleaned = 0
        if (-not $KeepState -and -not $KeepRuntime) {
            $cleaned = Clear-TransientRuntime
        }
        Write-Output "Session closed and metric recorded: $MetricsFile (card=$($state.card), tier=$($state.tier), attempts=$($state.attempt), runtime_cleaned=$cleaned)"
        exit 0
    }
}
