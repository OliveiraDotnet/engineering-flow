#Requires -Version 7
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$ScriptDir = Split-Path -Parent $PSCommandPath
$PackRoot = Split-Path -Parent $ScriptDir
$TemplateRoot = Join-Path $PackRoot "repo-template"
$ManifestPath = Join-Path $PackRoot "pack-manifest.txt"
$PackVersionPath = Join-Path $PackRoot "pack-version.txt"
$ArtifactMetadataPath = Join-Path $PackRoot "pack-artifacts.txt"
$CompatibilityRoot = Join-Path $PackRoot "compat\releases"
$ValidComponents = @(
    "core", "web", "sqlserver", "quality", "mobile"
)
$errors = New-Object System.Collections.Generic.List[string]
$manifestEntries = @()
$artifactEntries = @()

function Add-Error { param([string]$Message) $errors.Add($Message) | Out-Null }

function Get-RelativePath {
    param([string]$BasePath, [string]$Path)

    $baseFull = [IO.Path]::GetFullPath($BasePath)
    if (-not $baseFull.EndsWith([IO.Path]::DirectorySeparatorChar)) { $baseFull += [IO.Path]::DirectorySeparatorChar }
    $baseUri = New-Object System.Uri($baseFull)
    $pathUri = New-Object System.Uri([IO.Path]::GetFullPath($Path))
    return [Uri]::UnescapeDataString($baseUri.MakeRelativeUri($pathUri).ToString()).Replace('\', '/')
}

if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
    Add-Error "Missing pack manifest: $ManifestPath"
}
else {
    Get-Content -LiteralPath $ManifestPath | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#")) {
            $parts = $line -split '\|', 4
            if ($parts.Count -notin @(2, 3)) {
                Add-Error "Invalid manifest line: $line"
                return
            }
            $component = $parts[0].Trim()
            $sourcePath = $parts[1].Trim()
            $destinationPath = if ($parts.Count -eq 3) { $parts[2].Trim() } else { $sourcePath }
            if ($ValidComponents -notcontains $component) { Add-Error "Unknown manifest component '$component'." }
            if (-not $sourcePath) { Add-Error "Empty manifest source for '$component'." }
            if (-not $destinationPath) { Add-Error "Empty manifest destination for '$component'." }
            $manifestEntries += [pscustomobject]@{
                Component = $component
                Source = $sourcePath
                Destination = $destinationPath
            }
        }
    }

    $duplicates = $manifestEntries | Group-Object Destination | Where-Object { $_.Count -gt 1 }
    foreach ($duplicate in $duplicates) { Add-Error "Manifest destination appears more than once: $($duplicate.Name)" }

    foreach ($entry in $manifestEntries) {
        $source = Join-Path $TemplateRoot $entry.Source
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { Add-Error "Manifest source is missing: $($entry.Source)" }
    }

    $manifestSources = @($manifestEntries.Source | Sort-Object -Unique)
    $templateFiles = @(Get-ChildItem -LiteralPath $TemplateRoot -File -Recurse -Force | ForEach-Object { Get-RelativePath $TemplateRoot $_.FullName })
    foreach ($file in $templateFiles) {
        if ($manifestSources -notcontains $file) { Add-Error "Template file is not listed as a manifest source: $file" }
    }
}

if (-not (Test-Path -LiteralPath $PackVersionPath -PathType Leaf)) {
    Add-Error "Missing pack version file: $PackVersionPath"
}
else {
    $packVersion = (Get-Content -LiteralPath $PackVersionPath -Raw).Trim()
    if ($packVersion -notmatch '^\d+\.\d+\.\d+$') {
        Add-Error "Invalid semantic version in pack-version.txt: $packVersion"
    }
    elseif ((Get-Content -LiteralPath $ManifestPath -Raw) -notmatch "(?m)^# Engineering Flow manifest v$([regex]::Escape($packVersion))\s*$") {
        Add-Error "Manifest header version does not match pack-version.txt ($packVersion)."
    }
}

if (-not (Test-Path -LiteralPath $ArtifactMetadataPath -PathType Leaf)) {
    Add-Error "Missing artifact metadata: $ArtifactMetadataPath"
}
else {
    Get-Content -LiteralPath $ArtifactMetadataPath | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#")) {
            $parts = $line -split '\|', 4
            if ($parts.Count -ne 3) {
                Add-Error "Invalid artifact metadata line: $line"
                return
            }
            $artifactId = $parts[0].Trim()
            $destination = $parts[1].Trim()
            $ownership = $parts[2].Trim()
            if ($artifactId -notmatch '^[a-z0-9][a-z0-9.-]*$') { Add-Error "Invalid artifact id '$artifactId'." }
            if (-not $destination -or [IO.Path]::IsPathRooted($destination) -or $destination -match '(^|/)\.\.(/|$)|\\') {
                Add-Error "Invalid artifact destination '$destination'."
            }
            if ($ownership -notin @("managed", "merge", "seed")) { Add-Error "Invalid ownership '$ownership' for '$artifactId'." }
            $artifactEntries += [pscustomobject]@{
                Id = $artifactId
                Destination = $destination
                Ownership = $ownership
            }
        }
    }

    foreach ($duplicate in @($artifactEntries | Group-Object Id | Where-Object { $_.Count -gt 1 })) {
        Add-Error "Artifact id appears more than once: $($duplicate.Name)"
    }
    foreach ($duplicate in @($artifactEntries | Group-Object { $_.Destination.ToLowerInvariant() } | Where-Object { $_.Count -gt 1 })) {
        Add-Error "Artifact destination appears more than once: $($duplicate.Group[0].Destination)"
    }
    foreach ($entry in $manifestEntries) {
        if (@($artifactEntries | Where-Object { $_.Destination -eq $entry.Destination }).Count -ne 1) {
            Add-Error "Manifest destination must have exactly one artifact metadata entry: $($entry.Destination)"
        }
    }
    foreach ($artifact in $artifactEntries) {
        if (@($manifestEntries | Where-Object { $_.Destination -eq $artifact.Destination }).Count -ne 1) {
            Add-Error "Artifact metadata destination is not present once in the manifest: $($artifact.Destination)"
        }
    }

    foreach ($path in @("AGENTS.md")) {
        $artifact = @($artifactEntries | Where-Object { $_.Destination -eq $path })
        if ($artifact.Count -eq 1 -and $artifact[0].Ownership -ne "merge") {
            Add-Error "$path must use merge ownership."
        }
    }
    foreach ($artifact in @($artifactEntries | Where-Object { $_.Destination -like "docs/ai/*" })) {
        if ($artifact.Ownership -ne "seed") { Add-Error "Repository memory must use seed ownership: $($artifact.Destination)" }
    }
}

if (-not (Test-Path -LiteralPath $CompatibilityRoot -PathType Container)) {
    Add-Error "Missing compatibility catalog directory: $CompatibilityRoot"
}
else {
    foreach ($catalog in @(Get-ChildItem -LiteralPath $CompatibilityRoot -File -Filter "*.txt")) {
        $catalogEntries = @()
        Get-Content -LiteralPath $catalog.FullName | ForEach-Object {
            $line = $_.Trim()
            if ($line -and -not $line.StartsWith("#")) {
                $parts = $line -split '\|', 4
                if ($parts.Count -ne 3) {
                    Add-Error "Invalid compatibility line in '$($catalog.Name)': $line"
                    return
                }
                if ($parts[0] -notmatch '^[a-z0-9][a-z0-9.-]*$') { Add-Error "Invalid compatibility artifact id '$($parts[0])'." }
                if (-not $parts[1] -or [IO.Path]::IsPathRooted($parts[1]) -or $parts[1] -match '(^|/)\.\.(/|$)|\\') {
                    Add-Error "Invalid compatibility destination '$($parts[1])'."
                }
                if ($parts[2] -notmatch '^[a-f0-9]{64}$') { Add-Error "Invalid compatibility hash for '$($parts[0])'." }
                $catalogEntries += [pscustomobject]@{ Id = $parts[0]; Destination = $parts[1] }
            }
        }
        foreach ($duplicate in @($catalogEntries | Group-Object Id | Where-Object { $_.Count -gt 1 })) {
            Add-Error "Compatibility catalog '$($catalog.Name)' repeats artifact id '$($duplicate.Name)'."
        }
    }
}

$agentRoot = Join-Path $TemplateRoot ".agents\agents"
if (-not (Test-Path -LiteralPath $agentRoot -PathType Container)) {
    Add-Error "Missing shared agents directory: .agents/agents"
}
else {
    $agentFiles = @(Get-ChildItem -LiteralPath $agentRoot -File -Filter "*.md" -ErrorAction SilentlyContinue)
    if ($agentFiles.Count -ne 10) {
        Add-Error "Expected 10 specialist agents in .agents/agents, found $($agentFiles.Count)."
    }
    foreach ($agent in $agentFiles) {
        $content = Get-Content -LiteralPath $agent.FullName -Raw
        $frontmatter = [regex]::Match($content, '(?ms)\A---\s*\r?\n(.*?)\r?\n---')
        if (-not $frontmatter.Success) {
            Add-Error "Agent '$($agent.Name)' has invalid frontmatter."
            continue
        }

        $nameMatch = [regex]::Match($frontmatter.Groups[1].Value, '(?m)^name:\s*([^\r\n]+?)\r?$')
        $descriptionMatch = [regex]::Match($frontmatter.Groups[1].Value, '(?m)^description:\s*([^\r\n]+?)\r?$')
        if (-not $nameMatch.Success) { Add-Error "Agent '$($agent.Name)' is missing name."; continue }
        if (-not $descriptionMatch.Success) { Add-Error "Agent '$($agent.Name)' is missing description." }

        $name = $nameMatch.Groups[1].Value.Trim().Trim('"', "'")
        if ($name -notmatch '^[a-z0-9-]+$') { Add-Error "Agent '$($agent.Name)' has invalid name '$name'." }
        if ($name -ne [IO.Path]::GetFileNameWithoutExtension($agent.Name)) {
            Add-Error "Agent name '$name' does not match file '$($agent.Name)'."
        }

        $agentRel = ".agents/agents/$name.md"
        $agentOrigin = @($manifestEntries | Where-Object {
            $_.Source -eq $agentRel -and
            $_.Destination -eq $agentRel -and
            $_.Component -in $ValidComponents
        })
        if ($agentOrigin.Count -ne 1) {
            Add-Error "Agent '$($agent.Name)' must be listed once in pack-manifest.txt."
        }
    }
}

if (Test-Path -LiteralPath (Join-Path $TemplateRoot ".grok")) {
    Add-Error "Vendor-specific .grok directory must not exist in repo-template."
}

$governanceFiles = @{
    "AGENTS.md" = Join-Path $TemplateRoot "AGENTS.md"
    "agent-work-order" = Join-Path $TemplateRoot ".agents\skills\agent-work-order\SKILL.md"
    "delegate-to-harness" = Join-Path $TemplateRoot ".agents\skills\delegate-to-harness\SKILL.md"
}
foreach ($name in $governanceFiles.Keys) {
    if (-not (Test-Path -LiteralPath $governanceFiles[$name] -PathType Leaf)) {
        Add-Error "Missing governance artifact: $name."
    }
}
if (@($governanceFiles.Values | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) }).Count -eq 0) {
    $agentsGovernance = Get-Content -LiteralPath $governanceFiles["AGENTS.md"] -Raw
    $workOrderContract = Get-Content -LiteralPath $governanceFiles["agent-work-order"] -Raw
    $delegationContract = Get-Content -LiteralPath $governanceFiles["delegate-to-harness"] -Raw

    foreach ($required in @("sole decision authority", "Gate 1", "execution envelope", "Gate 2", "ok explícito do aprovador humano", "nunca force push", "BLOCKED_BY_DECISION")) {
        if (-not $agentsGovernance.Contains($required)) { Add-Error "AGENTS.md is missing governance marker '$required'." }
    }
    foreach ($required in @("Human-approved scope", "Allowed read areas", "Allowed modification areas", "Decision boundaries", "Escalation conditions", "READY_FOR_MANUAL_VALIDATION", "USER_DECISION_REQUIRED")) {
        if (-not $workOrderContract.Contains($required)) { Add-Error "Shared agent work-order contract is missing '$required'." }
    }
    foreach ($required in @("COMPLETED", "COMPLETED_WITH_CONCERNS", "BLOCKED_BY_DECISION", "UNABLE_TO_VALIDATE", "material change was not performed")) {
        if (-not $workOrderContract.Contains($required)) { Add-Error "Shared agent work-order contract is missing '$required'." }
    }
    if (-not $delegationContract.Contains("agent work order")) { Add-Error "Harness delegation entrypoint must reference the shared agent work-order contract." }
}

$harnessSkillPath = Join-Path $TemplateRoot ".agents\skills\harness-cycle\SKILL.md"
if (-not (Test-Path -LiteralPath $harnessSkillPath -PathType Leaf)) {
    Add-Error "Missing harness-cycle skill: $harnessSkillPath"
}
else {
    $harnessSkillContent = Get-Content -LiteralPath $harnessSkillPath -Raw
    if (-not $harnessSkillContent.Contains("only the harness (Implementor/Tester) runs the runners")) {
        Add-Error "harness-cycle/SKILL.md must state 'only the harness (Implementor/Tester) runs the runners'."
    }
}

# 6.3.0 contract markers: subagents per Tech Lead, circuit breakers, compile-skills
$p63Checks = @(
    @{ Path = (Join-Path $TemplateRoot "docs/engineering-flow/workflow.md"); Name = "workflow.md"; Markers = @("Não há Implementor nem Tester globais", "ef:budget", "DEPTH_EXCEEDED", "BUDGET_EXCEEDED", "retorno obrigatório ao delegador", "Commit só pelo Implementor-raiz", "compile-skills") },
    @{ Path = (Join-Path $TemplateRoot "docs/engineering-flow/roles-and-handoffs.md"); Name = "roles-and-handoffs.md"; Markers = @("TL → Implementor → Tester", "TL → Tester", "não existem Implementor nem Tester globais", "retorno obrigatório ao delegador", "DEPTH_EXCEEDED", "BUDGET_EXCEEDED") }
)
foreach ($p63 in $p63Checks) {
    if (-not (Test-Path -LiteralPath $p63.Path -PathType Leaf)) { Add-Error "Missing contract file: $($p63.Path)"; continue }
    $p63Text = Get-Content -LiteralPath $p63.Path -Raw
    foreach ($p63Marker in $p63.Markers) {
        if (-not $p63Text.Contains($p63Marker)) { Add-Error "$($p63.Name) is missing 6.3.0 marker '$p63Marker'." }
    }
}
$compileSkillPath = Join-Path $TemplateRoot ".agents/skills/compile-skills/SKILL.md"
if (-not (Test-Path -LiteralPath $compileSkillPath -PathType Leaf)) { Add-Error "Missing compile-skills skill: $compileSkillPath" }
elseif ((Get-Content -LiteralPath $compileSkillPath -Raw) -notmatch '(?m)^description:.*Gate 2') { Add-Error "compile-skills/SKILL.md description must carry the Gate 2 trigger." }

foreach ($c10Rel in @(
    "prompts/12-implementor-harness.md",
    "prompts/13-tester-harness.md",
    ".agents/skills/harness-cycle/SKILL.md"
)) {
    $c10File = Join-Path $TemplateRoot $c10Rel
    if (-not (Test-Path -LiteralPath $c10File -PathType Leaf)) {
        Add-Error "Missing C10 harness contract file: $c10Rel"
    }
    else {
        $c10Content = Get-Content -LiteralPath $c10File -Raw
        foreach ($c10Marker in @("docs/ai/decisions-and-pendencies.md", "docs/ai/external-boundaries.md", "BLOCKED_BY_DECISION")) {
            if (-not $c10Content.Contains($c10Marker)) {
                Add-Error "$c10Rel must reference '$c10Marker'."
            }
        }
    }
}

$skillFiles = Get-ChildItem -LiteralPath (Join-Path $TemplateRoot ".agents\skills") -File -Filter "SKILL.md" -Recurse -ErrorAction SilentlyContinue
foreach ($skill in $skillFiles) {
    $content = Get-Content -LiteralPath $skill.FullName -Raw
    $match = [regex]::Match($content, '(?ms)^---\s*\r?\nname:\s*([^\r\n]+)\r?\ndescription:\s*([^\r\n]+)\r?\n---')
    if (-not $match.Success) {
        Add-Error "Skill '$($skill.FullName)' has invalid required frontmatter."
        continue
    }

    $name = $match.Groups[1].Value.Trim()
    $folder = Split-Path -Leaf (Split-Path -Parent $skill.FullName)
    if ($name -ne $folder) { Add-Error "Skill name '$name' does not match folder '$folder'." }
    if ($name -notmatch '^[a-z0-9-]+$') { Add-Error "Skill '$name' violates naming rules." }
}

$genericFiles = @(
    Get-ChildItem -LiteralPath $TemplateRoot -File -Recurse -Force
    Get-Item -LiteralPath (Join-Path $PackRoot "README.md"), (Join-Path $PackRoot "MANUAL_DE_USO.md"), (Join-Path $PackRoot "INSTRUCOES_DETALHADAS.md"), (Join-Path $PackRoot "global\AGENTS.md")
)
$allText = ($genericFiles | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
foreach ($term in @("Aptos", "M & Y TECH", "Portal de Vendas", "projetos/")) {
    if ($allText -match [regex]::Escape($term)) { Add-Error "Obsolete organization-specific reference found: $term" }
}

$staleVersionPattern = '(?i)(?:Engineering Flow [345]\.[01]|\bv5\.[01]\b(?!\.)|padr[aã]o 5\.[01]\b(?!\.)|pack 5\.[01]\b(?!\.)|instala[cç][aã]o limpa(?: da)? v?5\.[01]\b(?!\.))'
$staleVersionHits = New-Object System.Collections.Generic.List[string]
$allPackFiles = @(Get-ChildItem -LiteralPath $PackRoot -File -Recurse -Force)
foreach ($packFile in $allPackFiles) {
    $relFile = Get-RelativePath $PackRoot $packFile.FullName
    if ($relFile -eq '.git' -or $relFile.StartsWith('.git/')) { continue }
    if ($relFile -eq 'CHANGELOG.md' -or $relFile.StartsWith('compat/') -or $relFile.StartsWith('tests/') -or $relFile -in @('scripts/update-agent-pack.sh', 'scripts/update-agent-pack.ps1')) { continue }
    $bytes = [IO.File]::ReadAllBytes($packFile.FullName)
    if ($bytes -contains 0) { continue }
    $fileText = [Text.Encoding]::UTF8.GetString($bytes)
    if ([regex]::IsMatch($fileText, $staleVersionPattern)) {
        $staleVersionHits.Add($relFile) | Out-Null
    }
}
if ($staleVersionHits.Count -gt 0) {
    Add-Error ("Obsolete version title (3.0/4.0/5.0/5.1) found in: " + (($staleVersionHits | Sort-Object) -join ', '))
}

foreach ($path in @("AGENTS.md", "docs/ai/runbook.md")) {
    $content = Get-Content -LiteralPath (Join-Path $TemplateRoot $path) -Raw
    if ($content -match '(?m)^dotnet (restore|build|test)$') { Add-Error "Unverified dotnet command remains in $path." }
}

$encodingChecker = Join-Path $TemplateRoot ".agents\skills\check-text-encoding\scripts\check-mojibake.ps1"
if (Test-Path -LiteralPath $encodingChecker -PathType Leaf) {
    & $encodingChecker -RepoPath $PackRoot -All
    if ($LASTEXITCODE -ne 0) { Add-Error "Text encoding validation failed." }
}
else {
    Add-Error "Missing PowerShell text encoding checker."
}

if ($errors.Count -gt 0) {
    $errors | ForEach-Object { Write-Error $_ }
    throw "Pack validation failed with $($errors.Count) error(s)."
}

Write-Host "Pack validation passed: manifest, shared skills, specialist agents and generic-content checks are valid."
