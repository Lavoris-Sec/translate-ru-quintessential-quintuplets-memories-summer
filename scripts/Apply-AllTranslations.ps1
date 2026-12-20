param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$ScenarioRoot,
    [string]$GameRoot,
    [switch]$ScenarioOnly
)

$ErrorActionPreference = 'Stop'

$RepositoryRoot = (Resolve-Path -LiteralPath $RepositoryRoot).Path
if (-not $ScenarioRoot) {
    $ScenarioRoot = Join-Path $RepositoryRoot 'work\goto01\scenario\scenario'
}
$ScenarioRoot = (Resolve-Path -LiteralPath $ScenarioRoot).Path
if (-not $GameRoot) {
    $GameRoot = Split-Path -Parent (Split-Path -Parent $ScenarioRoot)
}
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).Path

$translationRoot = Join-Path $RepositoryRoot 'translation'
$manifestPath = Join-Path $translationRoot 'goto01-apply-manifest.json'
$catalogScript = Join-Path $PSScriptRoot 'Apply-TranslationCatalog.ps1'
$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding utf8 | ConvertFrom-Json
if ($manifest.schemaVersion -ne 2) { throw 'Неизвестная версия манифеста перевода.' }
$processed = 0
$total = @($manifest.catalogs).Count
foreach ($catalog in @($manifest.catalogs)) {
    $catalogPath = Join-Path $translationRoot $catalog
    if (-not (Test-Path -LiteralPath $catalogPath)) { throw "Catalog file not found: $catalogPath" }
    & $catalogScript -ScenarioRoot $ScenarioRoot -CatalogPath $catalogPath 6>$null
    $processed++
    if ($processed % 20 -eq 0 -or $processed -eq $total) {
        Write-Progress -Activity 'Применение перевода' -Status "Сценарии: $processed из $total" -PercentComplete (100*$processed/$total)
    }
}
Write-Progress -Activity 'Применение перевода' -Completed

if ($ScenarioOnly) { return }
# Interface and system messages use the same English language slot as dialogue,
# but live outside the scenario folder.
foreach ($catalog in @($manifest.interfaceCatalogs)) {
    $catalogPath = Join-Path $translationRoot $catalog
    if (-not (Test-Path -LiteralPath $catalogPath)) { throw "Catalog file not found: $catalogPath" }
    & $catalogScript -ScenarioRoot $GameRoot -CatalogPath $catalogPath 6>$null
}

Write-Host "Перевод применён: $processed сценарных ресурсов и системные строки."
