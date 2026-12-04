param([Parameter(Mandatory)][string]$GameDirectory,[string]$Workspace=(Join-Path $env:LOCALAPPDATA 'QQ-RusPatch'),[switch]$Confirmed)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Installer.Common.ps1')
if (-not $Confirmed) { throw 'Запустите Restore-Original.cmd и подтвердите откат.' }
$repo=Split-Path -Parent $PSScriptRoot
$version=Read-JsonFile (Join-Path $repo 'game-version.json')
$GameDirectory=Get-GameDirectory $GameDirectory
$state=Get-GameStateDirectory $Workspace $GameDirectory
if (-not (Test-Path -LiteralPath $state)) { throw 'Резервная копия для этой папки игры не найдена.' }
Assert-GameClosed
$lock=[IO.File]::Open((Join-Path $state 'game.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    Restore-PendingTransaction $state $GameDirectory
    Assert-KnownGame $GameDirectory $version $state
    $original=Join-Path $state 'original'
    Assert-FileState $original $version.files
    $bytes=($version.files | Measure-Object size -Sum).Sum
    Assert-ReplacementSpace $Workspace $GameDirectory $bytes ([long](($version.files | Measure-Object size -Maximum).Maximum))
    Install-FileSet $original $GameDirectory $state $version.files 'original'
    Write-Host 'Оригинальные файлы восстановлены и проверены.' -ForegroundColor Green
} finally { $lock.Dispose() }
