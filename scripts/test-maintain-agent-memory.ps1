#Requires -Version 7
# Filtro de evidência 6.3.1: contrato + fixture "sem fechamento, nada é gravado" (gêmeo PowerShell).
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$ScriptDir = Split-Path -Parent $PSCommandPath
$PackRoot = Split-Path -Parent $ScriptDir
$Template = Join-Path $PackRoot "repo-template"
$Fix = Join-Path $PackRoot "tests/fixtures/learning-evidence/open-cycle"
$TempRoot = Join-Path ([IO.Path]::GetTempPath()) ("ef-learning-evidence-" + [Guid]::NewGuid().ToString("N"))

$script:Passed = 0

function Fail-Test {
    param([string]$Message)
    throw "FALHOU: $Message"
}

function Pass-Test {
    param([string]$Message)
    $script:Passed++
    Write-Host "PASSOU: $Message"
}

function Need-Marker {
    param([string]$File, [string]$Marker)
    $text = [IO.File]::ReadAllText($File)
    if (-not $text.Contains($Marker)) {
        $rel = $File.Substring($PackRoot.Length).TrimStart("\", "/")
        Fail-Test "$rel falta o marcador: $Marker"
    }
}

function Get-TreeHash {
    param([string]$Repo)
    $files = @(
        Get-ChildItem -LiteralPath (Join-Path $Repo "docs/ai") -File -Recurse
        Get-Item -LiteralPath (Join-Path $Repo "AGENTS.md")
    ) | Sort-Object FullName
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $concat = New-Object System.Text.StringBuilder
    foreach ($f in $files) {
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace("-", "").ToLowerInvariant()
        $rel = $f.FullName.Substring($Repo.Length).TrimStart("\", "/").Replace("\", "/")
        [void]$concat.Append($rel).Append(" ").AppendLine($hash)
    }
    $final = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($concat.ToString()))).Replace("-", "").ToLowerInvariant()
    $sha.Dispose()
    return $final
}

function Read-CandidateEnv {
    param([string]$Path)
    $map = @{}
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*#' -or $line.Trim() -eq "") { continue }
        $pair = $line.Split("=", 2)
        if ($pair.Count -eq 2) {
            $val = $pair[1].Trim()
            if (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'"))) {
                $val = $val.Substring(1, $val.Length - 2)
            }
            $map[$pair[0].Trim()] = $val
        }
    }
    return $map
}

function Get-DedupeKey {
    param([string]$Tipo, [string]$Escopo, [string]$Causa)
    $norm = {
        param($s)
        return $s.Trim().ToLowerInvariant()
    }
    $payload = (& $norm $Tipo) + "`n" + (& $norm $Escopo) + "`n" + (& $norm $Causa)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($payload))).Replace("-", "").ToLowerInvariant()
    $sha.Dispose()
    return $hash
}

function Invoke-MaybeWrite {
    param([string]$Repo)
    $c = Read-CandidateEnv (Join-Path $Repo "lesson-candidate.env")
    if ($c["ABERTURA"] -ne "1" -or $c["FECHAMENTO"] -ne "1" -or $c["EF_SCAN_CLEAN"] -ne "1") {
        return "nothing written: missing closing evidence or dirty scan"
    }
    $dest = Join-Path $Repo $c["DESTINO"]
    $dir = Split-Path -Parent $dest
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $key = Get-DedupeKey $c["TIPO"] $c["ESCOPO"] $c["CAUSA"]
    $text = ""
    if (Test-Path -LiteralPath $dest) { $text = [IO.File]::ReadAllText($dest) }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    if ($text.Contains("Dedupe-Key: $key")) {
        [IO.File]::AppendAllText($dest, "`nUpdated existing lesson Dedupe-Key: $key`n", $utf8)
    } else {
        [IO.File]::AppendAllText($dest, "`n## Lesson`nDedupe-Key: $key`n", $utf8)
    }
    return "written"
}

try {
    New-Item -ItemType Directory -Path $TempRoot | Out-Null

    $Skill = Join-Path $Template ".agents/skills/maintain-agent-memory/SKILL.md"
    $Harness = Join-Path $Template ".agents/skills/harness-cycle/SKILL.md"
    $Complete = Join-Path $Template ".agents/skills/complete-task/SKILL.md"
    $Roles = Join-Path $Template "docs/engineering-flow/roles-and-handoffs.md"
    $Workflow = Join-Path $Template "docs/engineering-flow/workflow.md"
    $Bugs = Join-Path $Template "docs/ai/recurring-bugs.md"
    $Agents = Join-Path $Template "AGENTS.md"
    $P06 = Join-Path $Template "prompts/06-update-agent-memory.md"
    $P11 = Join-Path $Template "prompts/11-complete-task.md"
    $P12 = Join-Path $Template "prompts/12-implementor-harness.md"
    $P13 = Join-Path $Template "prompts/13-tester-harness.md"

    Need-Marker $Skill "Single writer, after Gate 2"
    Need-Marker $Skill "If either is missing, write nothing"
    Need-Marker $Skill "complete-task"
    Need-Marker $Skill "There is no second write when ``harness-cycle`` finishes ``PASSED``"
    Need-Marker $Complete "único escritor"
    Need-Marker $Complete "Após o Gate 2"
    Need-Marker $Complete "Não grave no ``PASSED`` pré-Gate 2"
    Need-Marker $Harness "do not write"
    Need-Marker $Harness "single writer"
    Need-Marker $Workflow "único escritor"
    Need-Marker $P11 "filtro de evidência"
    Need-Marker $P11 "compile-skills"
    Need-Marker $P06 "after Gate 2"
    Need-Marker $P12 "fecha a lição com a suíte que você mesmo rodou"
    Need-Marker $P13 "nunca é escritor"
    Pass-Test "L-01/I-01/I-07: escritor único após Gate 2; prompts 11/12/13/06 citam o filtro"

    Need-Marker $Skill "Independent revalidation"
    Need-Marker $Skill "a role different from the author of the correction"
    Need-Marker $Skill "cannot"
    Need-Marker $Skill "test-status.json"
    Need-Marker $Skill "passed=true"
    Need-Marker $Workflow "revalidação independente"
    Need-Marker $P12 "revalidação independente"
    Pass-Test "I-02: revalidação independente (quem valida + artefato); Implementor não fecha com a própria suíte"

    $testerRows = @(Select-String -LiteralPath $Roles -Pattern '^\| `Tester`' | ForEach-Object { $_.Line })
    foreach ($row in $testerRows) {
        if ($row.Contains("maintain-agent-memory")) {
            Fail-Test "I-03: roles-and-handoffs.md ainda encaminha origem Tester para maintain-agent-memory"
        }
    }
    Need-Marker $Roles "O Tester e os demais subagentes só propõem candidatos em ``EVIDENCIA.md``; nunca disparam a skill."
    Need-Marker $Roles "o Tester nunca é escritor"
    Need-Marker $P13 "nunca é escritor"
    Pass-Test "I-03: mapa de transições não encaminha Tester para maintain-agent-memory"

    Need-Marker $Skill "ef_scan"
    Need-Marker $Skill "If the scan is dirty, refuse the write"
    Need-Marker $Workflow "ef_scan"
    Need-Marker $P06 "ef_scan"
    Pass-Test "I-05: scan de PII/segredos ligado a ef_scan; scan sujo recusa a escrita"

    Need-Marker $Skill "Do not write to ``AGENTS.md`` in this automatic hook"
    Need-Marker $Skill "Writing ``AGENTS.md`` before Gate 2 risks ``verify-envelope`` exit 11"
    Need-Marker $Harness "do not write"
    Need-Marker $Harness "AGENTS.md"
    Need-Marker $Complete "Não grave em ``AGENTS.md`` neste hook"
    $skillText = [IO.File]::ReadAllText($Skill)
    if ($skillText.Contains("Convenção curta: ``AGENTS.md``")) { Fail-Test "I-06: skill ainda lista AGENTS.md como destino curto do hook" }
    if ($skillText.Contains("Convenção visual: ``AGENTS.md``")) { Fail-Test "I-06: skill ainda lista AGENTS.md como destino visual do hook" }
    Pass-Test "I-06: hook automático não grava lição em AGENTS.md (destino docs/ai)"

    Need-Marker $Skill "idempotency / dedupe key"
    Need-Marker $Skill "tipo + escopo + causa"
    Need-Marker $Workflow "chave de idempotência"
    Need-Marker $Bugs "Dedupe-Key"
    Pass-Test "I-01: chave de idempotência tipo+escopo+causa; reexecução atualiza"

    Need-Marker $Agents "CNPJ"
    Need-Marker $Agents "e-mail pessoal"
    Need-Marker $Agents "telefone"
    Need-Marker $Agents "tokens"
    Need-Marker $Agents "connection strings"
    if ([IO.File]::ReadAllText($Bugs).Contains("Confidence: confirmed / suspected")) {
        Fail-Test "M-02: template ainda admite Confidence suspected"
    }
    if ([IO.File]::ReadAllText($Complete).Contains("Guarde fatos duráveis verificados em memória")) {
        Fail-Test "M-04: complete-task ainda manda guardar memória antes do filtro"
    }
    $inSection = $false
    foreach ($line in [IO.File]::ReadAllLines($Roles)) {
        if ($line.StartsWith("### 4.6 ")) { $inSection = $true }
        elseif ($inSection -and $line.StartsWith("---")) { break }
        elseif ($inSection -and $line.Contains("| Analista de segurança |")) {
            Fail-Test "M-01: §4.6 ainda repete a tabela por papel"
        }
    }
    Pass-Test "MINOR: PII alinhada no AGENTS.md; template sem suspected; complete-task unificado; §4.6 só remete à skill"

    $skillText = [IO.File]::ReadAllText($Skill)
    foreach ($tipo in @("Implementor", "Tester", "Analista de segurança", "Analista funcional", "Designer UX", "Desenvolvedor")) {
        if (-not $skillText.Contains("| $tipo |")) { Fail-Test "tabela da skill sem o tipo: $tipo" }
    }
    Pass-Test "L-02: tabela cobre os 6 tipos"

    if (-not (Test-Path -LiteralPath $Fix -PathType Container)) { Fail-Test "fixture ausente: $Fix" }
    $envFile = Join-Path $Fix "lesson-candidate.env"
    if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) { Fail-Test "fixture sem lesson-candidate.env" }

    $neg = Join-Path $TempRoot "open-cycle"
    New-Item -ItemType Directory -Path $neg | Out-Null
    Copy-Item -Path (Join-Path $Fix "*") -Destination $neg -Recurse -Force
    # Copy-Item com * pode omitir dirs começando com ponto em alguns hosts; garantir .agent-pack
    Copy-Item -Path (Join-Path $Fix ".agent-pack") -Destination (Join-Path $neg ".agent-pack") -Recurse -Force

    $hashBefore = Get-TreeHash $neg
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $agentsBefore = [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes((Join-Path $neg "AGENTS.md")))).Replace("-", "").ToLowerInvariant()
    $bugsBefore = [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes((Join-Path $neg "docs/ai/recurring-bugs.md")))).Replace("-", "").ToLowerInvariant()
    $out = Invoke-MaybeWrite $neg
    $hashAfter = Get-TreeHash $neg
    $agentsAfter = [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes((Join-Path $neg "AGENTS.md")))).Replace("-", "").ToLowerInvariant()
    $bugsAfter = [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes((Join-Path $neg "docs/ai/recurring-bugs.md")))).Replace("-", "").ToLowerInvariant()
    $sha.Dispose()
    if ($hashBefore -ne $hashAfter) { Fail-Test "I-04: ciclo aberto alterou docs/ai ou AGENTS.md" }
    if ($agentsBefore -ne $agentsAfter) { Fail-Test "I-04: AGENTS.md foi alterado sem fechamento" }
    if ($bugsBefore -ne $bugsAfter) { Fail-Test "I-04: recurring-bugs.md foi alterado sem fechamento" }
    if ($out -notlike "*nothing written: missing closing evidence*") { Fail-Test "I-04: filtro não recusou a escrita" }
    Pass-Test "I-04 fixture open-cycle: sem fechamento, nada é gravado em docs/ai nem em AGENTS.md"

    $pos = Join-Path $TempRoot "closed-control"
    New-Item -ItemType Directory -Path $pos | Out-Null
    Copy-Item -Path (Join-Path $Fix "*") -Destination $pos -Recurse -Force
    Copy-Item -Path (Join-Path $Fix ".agent-pack") -Destination (Join-Path $pos ".agent-pack") -Recurse -Force
    $envPath = Join-Path $pos "lesson-candidate.env"
    $envText = [IO.File]::ReadAllText($envPath).Replace("FECHAMENTO=0", "FECHAMENTO=1")
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [IO.File]::WriteAllText($envPath, $envText, $utf8)
    [void](Invoke-MaybeWrite $pos)
    $bugsPos = [IO.File]::ReadAllText((Join-Path $pos "docs/ai/recurring-bugs.md"))
    if (-not $bugsPos.Contains("Dedupe-Key:")) { Fail-Test "controle positivo: lição deveria ter sido gravada em docs/ai" }
    $agentsFix = [IO.File]::ReadAllBytes((Join-Path $Fix "AGENTS.md"))
    $agentsPos = [IO.File]::ReadAllBytes((Join-Path $pos "AGENTS.md"))
    if (@(Compare-Object $agentsFix $agentsPos).Count -ne 0) { Fail-Test "controle positivo: AGENTS.md não deveria ser gravado" }
    [void](Invoke-MaybeWrite $pos)
    $bugsPos2 = [IO.File]::ReadAllText((Join-Path $pos "docs/ai/recurring-bugs.md"))
    $count = ([regex]::Matches($bugsPos2, "(?m)^Dedupe-Key:")).Count
    if ($count -ne 1) { Fail-Test "idempotência: esperava 1 Dedupe-Key, encontrou $count" }
    if (-not $bugsPos2.Contains("Updated existing lesson")) { Fail-Test "idempotência: reexecução deveria atualizar" }
    Pass-Test "controle: com fechamento grava em docs/ai (não em AGENTS.md); reexecução atualiza a mesma chave"

    Write-Host "test-maintain-agent-memory.ps1: passou=$($script:Passed) falhou=0"
    exit 0
}
finally {
    if (Test-Path -LiteralPath $TempRoot) {
        $tmpBase = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
        $full = [IO.Path]::GetFullPath($TempRoot)
        if ($full.StartsWith($tmpBase, [StringComparison]::OrdinalIgnoreCase) -and ((Split-Path -Leaf $full) -like "ef-learning-evidence-*")) {
            Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
