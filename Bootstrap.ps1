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
$exitCode=0;$lock=$null;$transcript=$false
try {
    if (-not [Environment]::Is64BitOperatingSystem) { throw 'Поддерживается только 64-разрядная Windows.' }
    $packagePath = Join-Path $PSScriptRoot 'package-files.json'
    if ($Packaged -or (Test-Path -LiteralPath $packagePath)) {
        $package = Read-JsonFile $packagePath
        foreach ($file in $package.files) { Assert-Hash (Join-Path $PSScriptRoot $file.path) $file.sha256 }
    }
    $GameDirectory = Get-GameDirectory $GameDirectory -OfferChange:$Graphical
    Assert-GameClosed
    $dependencies = Read-JsonFile (Join-Path $PSScriptRoot 'dependencies.json')
    $version = Read-JsonFile (Join-Path $PSScriptRoot 'game-version.json')
    $details = @("Игра: $GameDirectory", "Рабочая папка и журналы: $Workspace")
    if ($Mode -eq 'Install') {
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
    Assert-Writable $GameDirectory
    New-Item -ItemType Directory -Force -Path $Workspace,(Join-Path $Workspace 'logs') | Out-Null
    $lock = [IO.File]::Open((Join-Path $Workspace 'launcher.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $log = Join-Path $Workspace ('logs/'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+$Mode+'.log')
    Start-Transcript -LiteralPath $log | Out-Null;$transcript=$true
    if ($Mode -eq 'Restore') {
        & (Join-Path $PSScriptRoot 'scripts/Restore-Original.ps1') -GameDirectory $GameDirectory -Workspace $Workspace -Confirmed
    } else {
        $framework = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue).Release
        if ($framework -lt $dependencies.requirements.netFrameworkRelease) {
            Write-Host "FreeMote требует .NET Framework 4.8: $($dependencies.requirements.netFrameworkUrl)"
            if (Confirm-PatchAction '.NET Framework 4.8' 'Открыть официальную страницу установки .NET Framework?') { Start-Process $dependencies.requirements.netFrameworkUrl }
            throw 'Установите .NET Framework 4.8 с подтверждением Windows и повторите запуск. Игра не изменена.'
        }
        Assert-InstallSpace $Workspace $GameDirectory ([long](($version.files | Measure-Object size -Maximum).Maximum))
        $pwsh = Get-PortableDependency $dependencies.powershell 'powershell' $Workspace
        $freemote = Get-PortableDependency $dependencies.freemote 'freemote' $Workspace
        & $pwsh -NoLogo -NoProfile -File (Join-Path $PSScriptRoot 'scripts/Install-Russian.ps1') -GameDirectory $GameDirectory -FreeMoteDirectory (Split-Path -Parent $freemote) -Workspace $Workspace -Confirmed
        if ($LASTEXITCODE -ne 0) { throw "Установка остановлена (код $LASTEXITCODE). Подробности: $log" }
    }
} catch {
    $exitCode=1
    Write-Host "Ошибка: $($_.Exception.Message)" -ForegroundColor Red
    if ($log) { Write-Host "Журнал: $log" }
    if ($Graphical) {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show("$($_.Exception.Message)`r`n`r`nЖурналы: $Workspace\logs",'Установка остановлена','OK','Error')
    }
} finally {
    if ($transcript) { Stop-Transcript | Out-Null }
    if ($lock) { $lock.Dispose() }
}
exit $exitCode
