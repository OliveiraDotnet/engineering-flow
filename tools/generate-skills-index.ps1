#Requires -Version 7
[CmdletBinding()]
param(
    [string]$SkillsRoot = '',
    [string]$OutputPath = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PackRoot = Split-Path -Parent $PSScriptRoot
if ($SkillsRoot) { $SkillsRoot = (Resolve-Path -LiteralPath $SkillsRoot).Path } else { $SkillsRoot = Join-Path $PackRoot 'repo-template/.agents/skills' }
$PackVersionFile = Join-Path $PackRoot 'pack-version.txt'
$Output = if ($OutputPath) { $OutputPath } else { Join-Path $PackRoot 'SKILLS-INDEX.md' }

if (-not (Test-Path -LiteralPath $SkillsRoot -PathType Container)) {
    throw "Missing skills root: $SkillsRoot"
}
if (-not (Test-Path -LiteralPath $PackVersionFile -PathType Leaf)) {
    throw "Missing pack version file: $PackVersionFile"
}
$packVersion = (Get-Content -LiteralPath $PackVersionFile -Raw).Trim()
if ($packVersion -notmatch '^(\d+\.\d+)\.\d+$') {
    throw "Invalid semantic version in ${PackVersionFile}: $packVersion"
}
$majorMinor = $Matches[1]

function Get-FrontmatterValue {
    param([string]$Content, [string]$Key)
    $match = [regex]::Match($Content, "(?ms)\A---\s*\r?\n(.*?)\r?\n---")
    if (-not $match.Success) { return '' }
    $line = [regex]::Match($match.Groups[1].Value, "(?m)^$([regex]::Escape($Key)):\s*(.+?)\r?$")
    if ($line.Success) { return $line.Groups[1].Value.Trim() }
    return ''
}

$rows = New-Object System.Collections.Generic.List[object]
Get-ChildItem -LiteralPath $SkillsRoot -Directory | Sort-Object Name | ForEach-Object {
    $skill = Join-Path $_.FullName 'SKILL.md'
    if (-not (Test-Path -LiteralPath $skill -PathType Leaf)) { return }
    $content = Get-Content -LiteralPath $skill -Raw
    $name = Get-FrontmatterValue $content 'name'
    if (-not $name) { $name = $_.Name }
    $description = Get-FrontmatterValue $content 'description'
    if (-not $description) { $description = 'ver SKILL.md' }
    $required = Get-FrontmatterValue $content 'input'
    if (-not $required) { $required = Get-FrontmatterValue $content 'entrada' }
    if (-not $required) { $required = Get-FrontmatterValue $content 'required-input' }
    if (-not $required) { $required = 'ver SKILL.md' }
    $rows.Add([pscustomobject]@{ Name = $name; Description = $description; Input = $required }) | Out-Null
}

function Escape-Cell([string]$Value) { return ($Value -replace '\|', '\|') }

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("# Índice de skills — SpecGuard $majorMinor") | Out-Null
$lines.Add('') | Out-Null
$lines.Add('Gerado por `tools/generate-skills-index.sh` a partir do frontmatter `name`/`description` de `repo-template/.agents/skills/*/SKILL.md`. O implementador lê este índice e carrega apenas a skill escolhida.') | Out-Null
$lines.Add('') | Out-Null
$lines.Add('| Nome | Quando usar | Entrada exigida |') | Out-Null
$lines.Add('|---|---|---|') | Out-Null
foreach ($row in ($rows | Sort-Object Name)) {
    $lines.Add(('| {0} | {1} | {2} |' -f (Escape-Cell $row.Name), (Escape-Cell $row.Description), (Escape-Cell $row.Input))) | Out-Null
}
$lines.Add('') | Out-Null
[IO.File]::WriteAllText($Output, ($lines -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
Write-Host "Wrote $Output ($($rows.Count) skills)."
