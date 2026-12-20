param([Parameter(Mandatory)][string]$GameDirectory,[Parameter(Mandatory)][string]$FreeMoteDirectory,[string]$Workspace=(Join-Path $env:LOCALAPPDATA 'QQ-RusPatch'),[switch]$Confirmed,[string]$ReportPath)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Installer.Common.ps1')
. (Join-Path $PSScriptRoot 'Archive.Tools.ps1')
. (Join-Path $PSScriptRoot 'Metrics.ps1')
$report=$ReportPath
$repo=Split-Path -Parent $PSScriptRoot
$lock=$null
$run=$null
function Remove-RunFolder([string]$Path) {
    $absoluteRun=[IO.Path]::GetFullPath($run)
    $allowed=[IO.Path]::GetFullPath((Join-Path $Workspace 'runs')).TrimEnd('\')+'\'
    $absolutePath=[IO.Path]::GetFullPath($Path)
    if (-not $absoluteRun.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -or
        $absoluteRun.Substring($allowed.Length) -notmatch '^[a-f0-9]{32}$' -or
        $absolutePath -notin @($absoluteRun,(Join-Path $absoluteRun 'source'),(Join-Path $absoluteRun 'verify'))) {
        throw 'Небезопасный путь очистки рабочей папки.'
    }
    if (Test-Path -LiteralPath $absolutePath) {
        $item = Get-Item -LiteralPath $absolutePath
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Рабочая папка перенаправлена.' }
        Remove-Item -LiteralPath $absolutePath -Recurse -Force
    }
}
try {
    if (-not $Confirmed) { throw 'Запустите Install-Russian.cmd и подтвердите установку.' }
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'Рабочая часть установщика требует портативный PowerShell 7 из Bootstrap.ps1.' }
    $GameDirectory=Get-GameDirectory $GameDirectory
    Assert-GameClosed
    $version=Read-JsonFile (Join-Path $repo 'game-version.json')
    $fontSpec=(Read-JsonFile (Join-Path $repo 'dependencies.json')).font
    $noto=Join-Path $repo "NotoSans-Regular.ttf"
    Assert-Hash $noto $fontSpec.sha256
    $state=Get-GameStateDirectory $Workspace $GameDirectory
    New-Item -ItemType Directory -Force -Path $state | Out-Null
    $lock=[IO.File]::Open((Join-Path $state 'game.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    Restore-PendingTransaction $state $GameDirectory
    Assert-KnownGame $GameDirectory $version $state
    $bytes=($version.files | Measure-Object size -Sum).Sum
    Assert-InstallSpace $Workspace $GameDirectory ([long](($version.files | Measure-Object size -Maximum).Maximum))
    Assert-Writable $GameDirectory
    $original=Get-VerifiedOriginals $GameDirectory $state $version
    $run=Join-Path $Workspace ('runs/'+[guid]::NewGuid().ToString('N'))
    $source=Join-Path $run 'source';$output=Join-Path $run 'output';$verify=Join-Path $run 'verify'
    $logRoot=Join-Path $Workspace ('logs/'+[IO.Path]::GetFileName($run))
    New-Item -ItemType Directory -Force -Path $run,$source,$output,$verify,$logRoot | Out-Null
    $decompiler=Join-Path $FreeMoteDirectory 'PsbDecompile.exe';$builder=Join-Path $FreeMoteDirectory 'PsBuild.exe'
    foreach ($path in $decompiler,$builder,(Join-Path $env:WINDIR 'Fonts/arial.ttf')) { if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Файл не найден: $path" } }
    foreach ($archive in 'scenario','config','motion','image') {
        Write-Host "Распаковка оригинала: $archive"
        Expand-GameArchive $archive $original $source $decompiler (Join-Path $logRoot 'source') $repo
    }
    $template=Join-Path $run 'template'
    New-Item -ItemType Directory -Path $template | Out-Null
    Copy-Item -LiteralPath "$source/config" -Destination $template -Recurse
    & (Join-Path $PSScriptRoot 'Apply-AllTranslations.ps1') -ScenarioRoot (Join-Path $source 'scenario/scenario') -GameRoot $source -ScenarioOnly
    & (Join-Path $PSScriptRoot 'Apply-Graphics.ps1') -Scope All -SourceRoot $source

    foreach ($archive in 'scenario','config','motion','image') {
        Write-Host "Сборка: $archive"
        Invoke-FreeMote $builder @('info-psb',(Join-Path $source "$archive/${archive}_info.psb.m.json")) $output (Join-Path $logRoot "build-$archive.log")
    }
    $baseline=Join-Path $run 'baseline.json'
    Save-ImageBaselineAndReleaseFiles $source $baseline
    foreach ($archive in 'scenario','config','motion','image') {
        Write-Host "Проверка собранного архива: $archive"
        Expand-GameArchive $archive $output $verify $decompiler (Join-Path $logRoot 'verify') $repo
    }
    Test-ArchiveRoundtrip $source $verify (Read-JsonFile $baseline) @('scenario','config','motion','image')
    & (Join-Path $PSScriptRoot 'Apply-Graphics.ps1') -Scope All -SourceRoot $verify -VerifyOnly

    Remove-RunFolder $source
    Remove-RunFolder $verify
    . "$PSScriptRoot/PrepareFonts.ps1"
    $arialDir=Join-Path $run 'arial'
    $notoDir=Join-Path $run 'noto'
    New-FontVariants
    . "$PSScriptRoot/GameCheck.ps1"
    . "$PSScriptRoot/Diagnostic.ps1"
    Invoke-Diagnostic
} catch {
    $failure=$_
    if($report){
        try{Add-ReportLine "Сбой рабочего скрипта: $($failure.Exception.GetType().Name), строка $($failure.InvocationInfo.ScriptLineNumber)"}catch{}
    }
    Write-Host "Ошибка: $($_.Exception.Message)" -ForegroundColor Red
    if ($logRoot) { Write-Host "Журналы: $logRoot" }
    exit 1
} finally {
    try { if ($run) { Remove-RunFolder $run } }
    catch { Write-Warning "Не удалось удалить временную папку $run. $($_.Exception.Message)" }
    finally { if ($lock) { $lock.Dispose() } }
}
