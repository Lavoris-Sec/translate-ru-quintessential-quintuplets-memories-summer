param(
    [ValidateSet('Install','Restore')][string]$Mode = 'Install',
    [string]$GameDirectory,
    [switch]$Graphical,
    [switch]$Packaged,
    [string]$Workspace = (Join-Path $env:LOCALAPPDATA 'QQ-RusPatch')
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'scripts/Installer.Common.ps1')
. (Join-Path $PSScriptRoot 'scripts/Dependency.Tools.ps1')
function Confirm-PatchAction([string]$Title,[string]$Text) {
    if ($Graphical) {
        Add-Type -AssemblyName System.Windows.Forms
        return [Windows.Forms.MessageBox]::Show($Text,$Title,'YesNo','Question','Button2') -eq 'Yes'
    }
    return (Read-Host 'Продолжить? (Д/Н)') -match '^(Д|д|Y|y)$'
}
function Resolve-PatchWorkspace([string]$Path) {
    $pathWithVariables = [Environment]::ExpandEnvironmentVariables($Path)
    if ($pathWithVariables -notmatch '^[A-Za-z]:[\\/]') { throw 'Укажите полный путь к рабочей папке, например D:\QQ-RusPatch.' }
    $resolved = [IO.Path]::GetFullPath($pathWithVariables).TrimEnd('\')
    if ($resolved -match '^[A-Za-z]:$') { throw 'Укажите отдельную папку, например D:\QQ-RusPatch.' }
    $gamePath = $GameDirectory.TrimEnd('\')
    if ($resolved -eq $gamePath -or $resolved.StartsWith($gamePath+'\',[StringComparison]::OrdinalIgnoreCase) -or
        $gamePath.StartsWith($resolved+'\',[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Выберите рабочую папку отдельно от папки игры.'
    }
    if (Test-Path -LiteralPath $resolved -PathType Leaf) { throw "Путь уже занят файлом: $resolved" }
    if (-not (Test-Path -LiteralPath ([IO.Path]::GetPathRoot($resolved)) -PathType Container)) {
        throw "Диск рабочей папки недоступен: $resolved"
    }
    if ($Mode -eq 'Install') { Assert-InstallSpace $resolved $GameDirectory $largestFile }
    else {
        $state = Get-GameStateDirectory $resolved $GameDirectory
        if (-not (Test-Path -LiteralPath (Join-Path $state 'original') -PathType Container)) {
            throw 'В этой рабочей папке нет оригиналов выбранной игры. Укажите рабочую папку, использованную при установке.'
        }
    }
    return $resolved
}
$exitCode=0;$lock=$null;$transcript=$false
try {
    if (-not [Environment]::Is64BitOperatingSystem) { throw 'Поддерживается только 64-разрядная Windows.' }
    $packagePath = Join-Path $PSScriptRoot 'package-files.json'
    if ($Packaged -or (Test-Path -LiteralPath $packagePath)) {
        $package = Read-JsonFile $packagePath
        foreach ($file in $package.files) { Assert-Hash (Join-Path $PSScriptRoot $file.path) $file.sha256 }
    }
    $version = Read-JsonFile (Join-Path $PSScriptRoot 'game-version.json')
    $GameDirectory = Get-GameDirectory $GameDirectory -OfferChange:$Graphical -Version $version
    Assert-GameClosed
    Assert-GameFiles $GameDirectory $version
    $largestFile = [long](($version.files | Measure-Object size -Maximum).Maximum)
    $defaultWorkspace = Join-Path $env:LOCALAPPDATA 'QQ-RusPatch'
    $gameKey = Split-Path -Leaf (Get-GameStateDirectory $defaultWorkspace $GameDirectory)
    $savedWorkspace = Join-Path $defaultWorkspace "workspace-$gameKey.json"
    if ($Graphical -and -not $PSBoundParameters.ContainsKey('Workspace')) {
        if (Test-Path -LiteralPath $savedWorkspace -PathType Leaf) {
            try { $Workspace = (Read-JsonFile $savedWorkspace).path }
            catch { Write-Warning 'Не удалось прочитать последний путь к рабочей папке.' }
        }
        $prompt = if ($Mode -eq 'Install') {
            'Вставьте путь к рабочей папке. На её диске нужно 29 ГБ свободного места.'
        } else { 'Укажите рабочую папку, где установщик сохранил оригиналы игры.' }
        $Workspace = Select-PatchDirectory 'Рабочая папка' $prompt $Workspace { param($entry) Resolve-PatchWorkspace $entry }
    } else {
        $Workspace = Resolve-PatchWorkspace $Workspace
    }
    $dependencies = Read-JsonFile (Join-Path $PSScriptRoot 'dependencies.json')
    $details = @("Игра: $GameDirectory", "Рабочая папка и журналы: $Workspace")
    if ($Mode -eq 'Install') {
        $font = Join-Path $env:WINDIR 'Fonts/arial.ttf'
        if (-not (Test-Path -LiteralPath $font -PathType Leaf)) {
            throw "Для русского текста нужен системный шрифт Arial. Файл не найден: $font"
        }
        $framework = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue).Release
        if ($framework -lt $dependencies.requirements.netFrameworkRelease) {
            Write-Host "FreeMote требует .NET Framework 4.8: $($dependencies.requirements.netFrameworkUrl)"
            if (Confirm-PatchAction '.NET Framework 4.8' 'Открыть официальную страницу установки .NET Framework?') { Start-Process $dependencies.requirements.netFrameworkUrl }
            throw 'Установите .NET Framework 4.8 с подтверждением Windows и повторите запуск. Игра не изменена.'
        }
        $state = Get-GameStateDirectory $Workspace $GameDirectory
        if (Test-Path -LiteralPath (Join-Path $state 'transaction.json') -PathType Leaf) {
            # The worker must recover the interrupted replacement before reading the game hashes.
            Write-Host 'Обнаружена незавершённая операция. Перед сборкой рабочий скрипт восстановит файлы по журналу.'
        } else {
            Write-Host 'Проверка версии и файлов игры по SHA-256...'
            Assert-KnownGame $GameDirectory $version $state
        }
        $details += 'Будут заменены 10 файлов: сценарий, конфигурация, шрифт, меню и изображения. Чистые оригиналы будут сохранены один раз.'
        $details += 'При отсутствии проверенного кэша будут скачаны:'
        foreach ($name in 'powershell','freemote') {
            $dep = $dependencies.$name
            $details += "$name $($dep.version) ($([math]::Round($dep.size/1MB,1)) МБ): $($dep.url)"
        }
        $details += 'FreeMote: Ulysses Wu, CC BY-NC-SA 4.0. Системные установки и PATH не меняются.'
    } else {
        $details += 'Будут возвращены 10 проверенных оригинальных файлов. Загрузки не нужны.'
    }
    $details | ForEach-Object { Write-Host $_ }
    if (-not (Confirm-PatchAction 'Русификатор QQ Memories' (($details -join "`r`n`r`n")+"`r`n`r`nПродолжить?"))) {
        Write-Host 'Отменено. Файлы игры не изменены.'
        if ($Graphical) { exit 2 }
        return
    }
    New-Item -ItemType Directory -Force -Path $defaultWorkspace | Out-Null
    try { $lock = [IO.File]::Open((Join-Path $defaultWorkspace 'launcher.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None) }
    catch [IO.IOException] { throw 'Не удалось открыть журнал блокировки. Закройте другой установщик или программу отката и повторите запуск.' }
    Assert-GameClosed
    Assert-Writable $GameDirectory
    New-Item -ItemType Directory -Force -Path (Join-Path $Workspace 'logs') | Out-Null
    $log = Join-Path $Workspace ('logs/'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+$Mode+'.log')
    Start-Transcript -LiteralPath $log | Out-Null;$transcript=$true
    if ($Mode -eq 'Restore') {
        & (Join-Path $PSScriptRoot 'scripts/Restore-Original.ps1') -GameDirectory $GameDirectory -Workspace $Workspace -Confirmed
    } else {
        Assert-InstallSpace $Workspace $GameDirectory $largestFile
        $pwsh = Get-PortableDependency $dependencies.powershell 'powershell' $Workspace
        $freemote = Get-PortableDependency $dependencies.freemote 'freemote' $Workspace
        & $pwsh -NoLogo -NoProfile -File (Join-Path $PSScriptRoot 'scripts/Install-Russian.ps1') -GameDirectory $GameDirectory -FreeMoteDirectory (Split-Path -Parent $freemote) -Workspace $Workspace -Confirmed
        if ($LASTEXITCODE -ne 0) { throw "Установка остановлена (код $LASTEXITCODE). Подробности: $log" }
        try { Save-JsonFile @{path=$Workspace} $savedWorkspace }
        catch { Write-Warning "Не удалось запомнить рабочую папку. Для отката выберите её вручную: $Workspace" }
    }
} catch [OperationCanceledException] {
    $exitCode=2
} catch {
    $exitCode=1
    Write-Host "Ошибка: $($_.Exception.Message)" -ForegroundColor Red
    if ($log) { Write-Host "Журнал: $log" }
    if ($Graphical) {
        Add-Type -AssemblyName System.Windows.Forms
        $message = $_.Exception.Message
        if ($log) { $message += "`r`n`r`nЖурнал: $log" }
        [void][Windows.Forms.MessageBox]::Show($message,'Установка остановлена','OK','Error')
    }
} finally {
    if ($transcript) { Stop-Transcript | Out-Null }
    if ($lock) { $lock.Dispose() }
}
exit $exitCode
