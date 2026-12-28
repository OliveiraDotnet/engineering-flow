#Requires -Version 7
# SpecGuard 6.3.3: tela nova segue o padrão visual do sistema existente (gêmeo PowerShell).
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$ScriptDir = Split-Path -Parent $PSCommandPath
$PackRoot = Split-Path -Parent $ScriptDir
$Template = Join-Path $PackRoot "repo-template"

$script:Passed = 0

function Fail-Test {
    param([string]$Message)
    Write-Error "FALHOU: $Message" -ErrorAction Continue
    exit 1
}

function Pass-Test {
    param([string]$Message)
    $script:Passed++
    Write-Host "PASSOU: $Message"
}

function Get-Text {
    param([string]$File)
    return [IO.File]::ReadAllText($File)
}

function Need-Marker {
    param([string]$File, [string]$Marker)
    if (-not (Get-Text $File).Contains($Marker)) {
        $rel = $File.Substring($PackRoot.Length).TrimStart("\", "/")
        Fail-Test "$rel falta o marcador: $Marker"
    }
}

function Get-RuleLine {
    param([string]$File, [string]$Anchor)
    foreach ($line in [IO.File]::ReadAllLines($File)) {
        if ($line.Contains($Anchor)) { return $line }
    }
    return $null
}

function Test-Order {
    param([string]$File, [string]$Anchor, [string[]]$Steps)
    $line = Get-RuleLine $File $Anchor
    if ($null -eq $line) { Fail-Test "$File sem a busca do padrão visual" }
    $positions = @()
    foreach ($step in $Steps) {
        $idx = $line.IndexOf($step, [StringComparison]::Ordinal)
        if ($idx -lt 0) { Fail-Test "$File : faltam etapas da ordem de busca" }
        $positions += $idx
    }
    if (-not ($positions[0] -lt $positions[1] -and $positions[1] -lt $positions[2])) {
        Fail-Test "$File : ordem de busca fora do plano (documentado, layout/tema, tela mais parecida)"
    }
}

function Test-EnglishRule {
    param([string]$File)
    Need-Marker $File "creates a new screen, or a screen with no clear equivalent, in a repository that already has a UI"
    Test-Order $File "search for the existing visual pattern in this order" @(
        "(1) the project's documented visual pattern",
        "(2) the layout, master page, theme, shared CSS, and components already in use",
        "(3) the most similar existing screen"
    )
    Need-Marker $File "record in the plan which screen or file was the reference"
    Need-Marker $File "copy the structure, spacing, components, and states of that reference"
    Need-Marker $File "do not design by guesswork: ask the human for a reference screen and wait"
    Need-Marker $File "Only if the human says there is no reference"
    Need-Marker $File "use a neutral minimum and state that explicitly in the plan for approval"
    Need-Marker $File "Do not adopt Apple, Material, Fluent, or Carbon as the system's visual"
    Need-Marker $File "always prevails over any external guide"
    Need-Marker $File "must not change routes, binding, rules, or content"
}

function Test-PortugueseRule {
    param([string]$File)
    Need-Marker $File "cria uma tela nova, ou uma tela sem equivalente claro, num repositório que já tem interface"
    Test-Order $File "procure o padrão visual existente nesta ordem" @(
        "(1) o padrão visual documentado do projeto",
        "(2) o layout, master page, tema, CSS compartilhado e componentes já usados",
        "(3) a tela existente mais parecida"
    )
    Need-Marker $File "registre no plano qual tela ou arquivo serviu de referência"
    Need-Marker $File "copie estrutura, espaçamento, componentes e estados dessa referência"
    Need-Marker $File "não desenhe no chute: peça ao humano uma tela de referência e espere"
    Need-Marker $File "Só se o humano disser que não há referência"
    Need-Marker $File "use um mínimo neutro e deixe isso explícito no plano para aprovação"
    Need-Marker $File "não adote Apple, Material, Fluent ou Carbon como visual do sistema"
    Need-Marker $File "sempre prevalece sobre qualquer guia externo"
    Need-Marker $File "não deve mudar rota, binding, regra ou conteúdo"
}

$WebDotnet = Join-Path $Template ".agents/skills/web-dotnet/SKILL.md"
$Frontend = Join-Path $Template ".agents/agents/frontend-web.md"
$WebApp = Join-Path $Template ".agents/skills/web-app/SKILL.md"
$Mobile = Join-Path $Template ".agents/skills/mobile-app/SKILL.md"

Test-EnglishRule $WebDotnet
$step2 = @([IO.File]::ReadAllLines($WebDotnet) | Where-Object { $_ -match '^2\. ' })
if ($step2.Count -eq 0 -or -not $step2[0].Contains("ask the human for a reference screen and wait")) {
    Fail-Test "web-dotnet: a regra não está no passo 2"
}
Pass-Test "P-01..P-04/P-08: web-dotnet passo 2 busca o padrão, registra a referência, pede tela de referência e espera"

Test-EnglishRule $Frontend
Pass-Test "P-05: frontend-web traz a mesma regra"

Test-PortugueseRule $WebApp
Need-Marker $WebApp "SPA, HTML ou ASP clássico"
Pass-Test "P-06: web-app traz a frase equivalente para SPA, HTML e ASP clássico"

Test-PortugueseRule $Mobile
Need-Marker $Mobile "tela nova em app existente"
Pass-Test "P-07: mobile-app traz a frase equivalente para tela nova em app existente"

$themeFiles = @(Get-ChildItem -LiteralPath $Template -Recurse -File | Where-Object { $_.Name -match '(?i)theme|tema' })
if ($themeFiles.Count -gt 0) { Fail-Test "P-09: arquivo de tema encontrado no repo-template" }
Pass-Test "P-09: nenhum arquivo de tema no repo-template"

Write-Host "test-existing-pattern.ps1: passou=$script:Passed falhou=0"
exit 0
