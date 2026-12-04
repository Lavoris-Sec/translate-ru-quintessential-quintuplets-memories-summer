param([Parameter(Mandatory)][string]$GameDirectory,[Parameter(Mandatory)][string]$FreeMoteDirectory,[string]$Workspace=(Join-Path $env:LOCALAPPDATA 'QQ-RusPatch'),[switch]$Confirmed)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Installer.Common.ps1')
. (Join-Path $PSScriptRoot 'Archive.Tools.ps1')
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
    $patchVersion=(Read-JsonFile (Join-Path $repo 'version.json')).version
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
    foreach ($archive in 'scenario','config','font','motion','image') {
        Write-Host "Распаковка оригинала: $archive"
        Expand-GameArchive $archive $original $source $decompiler (Join-Path $logRoot 'source') $repo
    }
    $font=Join-Path $env:WINDIR 'Fonts/arial.ttf'
    $fontInfo=Join-Path $source 'font/font_info.psb.m.json';$fontDoc=Read-JsonFile $fontInfo
    Copy-Item -LiteralPath $font -Destination (Join-Path $source 'font/font/textru.ttf.m')
    $fontDoc.file_info | Add-Member -NotePropertyName 'textru.ttf.m' -NotePropertyValue @(0,(Get-Item -LiteralPath $font).Length) -Force
    Save-JsonFile $fontDoc $fontInfo
    $initPath=Join-Path $source 'config/config/init.psb.m.json';$init=Read-JsonFile $initPath
    $init.fontList=@($init.fontList | Where-Object { $_ -is [string] -or $_.face -ne 'textru' })+@([pscustomobject]@{face='textru';file='textru.ttf'})
    Save-JsonFile $init $initPath
    $languagePath=Join-Path $source 'config/config/language.psb.m.json';$languages=Read-JsonFile $languagePath
    $english=@($languages | Where-Object prefix -eq en)
    if ($english.Count -ne 1) { throw 'Не удалось определить английский языковой слот.' }
    if (-not $english[0].facemap) { $english[0] | Add-Member -NotePropertyName facemap -NotePropertyValue ([pscustomobject]@{}) }
    $english[0].facemap | Add-Member -NotePropertyName text -NotePropertyValue textru -Force
    Save-JsonFile $languages $languagePath
    & (Join-Path $PSScriptRoot 'Apply-AllTranslations.ps1') -ScenarioRoot (Join-Path $source 'scenario/scenario') -GameRoot $source
    & (Join-Path $PSScriptRoot 'Apply-Graphics.ps1') -SourceRoot $source
    & (Join-Path $PSScriptRoot 'Add-EndingCredit.ps1') -SourceRoot $source
    foreach ($archive in 'scenario','config','font','motion','image') {
        Write-Host "Сборка: $archive"
        Invoke-FreeMote $builder @('info-psb',(Join-Path $source "$archive/${archive}_info.psb.m.json")) $output (Join-Path $logRoot "build-$archive.log")
    }
    $built=Get-FileState $output @($version.files.name)
    foreach ($file in $built) { if ($file.size -le 0) { throw "Пустой результат сборки: $($file.name)" } }
    Write-Host 'Сверка контрольных сумм исходных изображений перед освобождением места...'
    $imageBaselinePath = Join-Path $run 'image-baseline.json'
    Save-ImageBaselineAndReleaseFiles $source $imageBaselinePath
    foreach ($archive in 'scenario','config','font','motion','image') {
        Write-Host "Проверка собранного архива: $archive"
        Expand-GameArchive $archive $output $verify $decompiler (Join-Path $logRoot 'verify') $repo
    }
    Test-ArchiveRoundtrip $source $verify (Read-JsonFile $imageBaselinePath)
    & (Join-Path $PSScriptRoot 'Apply-Graphics.ps1') -SourceRoot $verify -VerifyOnly
    & (Join-Path $PSScriptRoot 'Add-EndingCredit.ps1') -SourceRoot $verify -VerifyOnly
    Assert-Hash (Join-Path $verify 'font/font/textru.ttf.m') (Get-Sha $font)
    Remove-RunFolder $source
    Remove-RunFolder $verify
    Assert-KnownGame $GameDirectory $version $state
    Assert-ReplacementSpace $Workspace $GameDirectory $bytes ([long](($built | Measure-Object size -Maximum).Maximum))
    Install-FileSet $output $GameDirectory $state $built $patchVersion
    Save-JsonFile @{version=$patchVersion;files=$built;verifiedResources=$true;completed=(Get-Date).ToString('o')} (Join-Path $logRoot 'result.json')
    Write-Host "Готово. Выберите русский текст в английском языковом слоте. Оригиналы: $original" -ForegroundColor Green
} catch {
    Write-Host "Ошибка: $($_.Exception.Message)" -ForegroundColor Red
    if ($logRoot) { Write-Host "Журналы: $logRoot" }
    exit 1
} finally {
    try { if ($run) { Remove-RunFolder $run } }
    catch { Write-Warning "Не удалось удалить временную папку $run. $($_.Exception.Message)" }
    finally { if ($lock) { $lock.Dispose() } }
}
