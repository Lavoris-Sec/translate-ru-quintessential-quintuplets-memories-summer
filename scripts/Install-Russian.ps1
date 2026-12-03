param(
    [string]$GameDirectory,
    [string]$FreeMoteDirectory,
    [string]$Workspace
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

function Select-Folder([string]$message) {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = [System.Windows.Forms.FolderBrowserDialog]::new()
    $dialog.Description = $message
    $dialog.ShowNewFolderButton = $false
    try {
        if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { throw 'Папка не выбрана.' }
        return $dialog.SelectedPath
    } finally { $dialog.Dispose() }
}

function Run-Tool([string]$exe, [string[]]$arguments, [string]$directory) {
    Push-Location -LiteralPath $directory
    try {
        & $exe @arguments
        if ($LASTEXITCODE -ne 0) { throw "Ошибка программы $exe (код $LASTEXITCODE)." }
    } finally { Pop-Location }
}

try {
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'Требуется PowerShell 7.' }
    if (-not $GameDirectory) { $GameDirectory = Select-Folder 'Выберите папку windata установленной игры' }
    if (-not $FreeMoteDirectory) { $FreeMoteDirectory = Select-Folder 'Выберите папку FreeMote с PsbDecompile.exe и PsBuild.exe' }
    $GameDirectory = (Resolve-Path -LiteralPath $GameDirectory).Path
    $FreeMoteDirectory = (Resolve-Path -LiteralPath $FreeMoteDirectory).Path
    $decompiler = Join-Path $FreeMoteDirectory 'PsbDecompile.exe'
    $builder = Join-Path $FreeMoteDirectory 'PsBuild.exe'
    $font = Join-Path $env:WINDIR 'Fonts\arial.ttf'
    foreach ($path in @($decompiler, $builder, $font)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Файл не найден: $path" }
    }
    $files = @('scenario_info.psb.m', 'scenario_body.bin', 'config_info.psb.m', 'config_body.bin', 'font_info.psb.m', 'font_body.bin')
    foreach ($name in $files) {
        if (-not (Test-Path -LiteralPath (Join-Path $GameDirectory $name) -PathType Leaf)) { throw "В папке игры отсутствует $name. Выберите именно windata." }
    }
    if (Get-Process -Name 'goto01' -ErrorAction SilentlyContinue) { throw 'Закройте игру перед установкой.' }
    if (-not $Workspace) { $Workspace = Join-Path $repo 'work\installer' }
    New-Item -ItemType Directory -Force -Path $Workspace | Out-Null
    $Workspace = (Resolve-Path -LiteralPath $Workspace).Path
    $run = Join-Path $Workspace ([guid]::NewGuid().ToString('N'))
    $backup = Join-Path $run 'backup'
    $source = Join-Path $run 'source'
    $output = Join-Path $run 'output'
    $verify = Join-Path $run 'verify'
    foreach ($dir in @($backup, $source, $output, $verify)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    foreach ($name in $files) { Copy-Item -LiteralPath (Join-Path $GameDirectory $name) -Destination $backup }
    Write-Host "Резервная копия: $backup"

    foreach ($archive in @('scenario', 'config', 'font')) {
        Write-Host "Распаковка: $archive"
        Run-Tool $decompiler @('info-psb', '-k', '523aad2de7132', '-l', '131', (Join-Path $backup "${archive}_info.psb.m"), '-o', (Join-Path $source $archive), '-a') $run
    }
    $fontInfo = Join-Path $source 'font\font_info.psb.m.json'
    $initPath = Join-Path $source 'config\config\init.psb.m.json'
    $languagePath = Join-Path $source 'config\config\language.psb.m.json'
    $fontDoc = Get-Content -LiteralPath $fontInfo -Raw -Encoding utf8 | ConvertFrom-Json
    $init = Get-Content -LiteralPath $initPath -Raw -Encoding utf8 | ConvertFrom-Json
    $languages = @(Get-Content -LiteralPath $languagePath -Raw -Encoding utf8 | ConvertFrom-Json)
    $english = @($languages | Where-Object { $_.prefix -eq 'en' })
    if ($english.Count -ne 1) { throw 'Не удалось однозначно определить английский язык в конфигурации.' }
    $fontName = 'textru.ttf.m'
    Copy-Item -LiteralPath $font -Destination (Join-Path $source "font\font\$fontName") -Force
    $fontDoc.file_info | Add-Member -NotePropertyName $fontName -NotePropertyValue @(0, (Get-Item -LiteralPath $font).Length) -Force
    $init.fontList = @($init.fontList | Where-Object { $_ -is [string] -or $_.face -ne 'textru' }) + @([pscustomobject]@{face='textru'; file='textru.ttf'})
    if (-not $english[0].facemap) { $english[0] | Add-Member -NotePropertyName 'facemap' -NotePropertyValue ([pscustomobject]@{}) }
    $english[0].facemap | Add-Member -NotePropertyName 'text' -NotePropertyValue 'textru' -Force
    ConvertTo-Json -InputObject $fontDoc -Depth 100 | Set-Content -LiteralPath $fontInfo -Encoding utf8
    ConvertTo-Json -InputObject $init -Depth 100 | Set-Content -LiteralPath $initPath -Encoding utf8
    ConvertTo-Json -InputObject $languages -Depth 100 | Set-Content -LiteralPath $languagePath -Encoding utf8

    Write-Host 'Применение перевода...'
    & (Join-Path $PSScriptRoot 'Apply-AllTranslations.ps1') -ScenarioRoot (Join-Path $source 'scenario\scenario') -GameRoot $source
    foreach ($archive in @('scenario', 'config', 'font')) {
        Write-Host "Сборка: $archive"
        Run-Tool $builder @('info-psb', (Join-Path $source "$archive\${archive}_info.psb.m.json")) $output
        foreach ($suffix in @('info.psb.m', 'body.bin')) {
            $path = Join-Path $output "${archive}_$suffix"
            if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -eq 0) { throw "Результат сборки отсутствует или пуст: $path" }
        }
    }
    foreach ($archive in @('scenario', 'config', 'font')) {
        Write-Host "Проверка архива: $archive"
        Run-Tool $decompiler @('info-psb', '-k', '523aad2de7132', '-l', '131', (Join-Path $output "${archive}_info.psb.m"), '-o', (Join-Path $verify $archive), '-a') $run
    }
    $verifyInit = Get-Content -LiteralPath (Join-Path $verify 'config\config\init.psb.m.json') -Raw -Encoding utf8 | ConvertFrom-Json
    $verifyLang = @(Get-Content -LiteralPath (Join-Path $verify 'config\config\language.psb.m.json') -Raw -Encoding utf8 | ConvertFrom-Json | Where-Object { $_.prefix -eq 'en' })
    $verifyFont = Join-Path $verify 'font\font\textru.ttf.m'
    if (-not ($verifyInit.fontList | Where-Object { $_.face -eq 'textru' -and $_.file -eq 'textru.ttf' }) -or $verifyLang.Count -ne 1 -or $verifyLang[0].facemap.text -ne 'textru') { throw 'Не прошла проверка конфигурации шрифта.' }
    if (-not (Test-Path -LiteralPath $verifyFont) -or (Get-FileHash -LiteralPath $font).Hash -ne (Get-FileHash -LiteralPath $verifyFont).Hash) { throw 'Не прошла проверка файла шрифта.' }
    $sample = Join-Path $verify 'scenario\scenario\up05_10_01.txt.scn.m.json'
    $sampleDoc = Get-Content -LiteralPath $sample -Raw -Encoding utf8 | ConvertFrom-Json
    if ($sampleDoc.scenes[0].texts[0][1][1][1] -notmatch '[А-Яа-яЁё]') { throw 'Не прошла проверка русского текста в сценарии.' }
    if (Get-Process -Name 'goto01' -ErrorAction SilentlyContinue) { throw 'Игра запущена. Закройте её и повторите установку.' }
    Write-Host 'Установка проверенных архивов...'
    try {
        foreach ($name in $files) { Copy-Item -LiteralPath (Join-Path $output $name) -Destination (Join-Path $GameDirectory $name) -Force }
        foreach ($name in $files) {
            if ((Get-FileHash -LiteralPath (Join-Path $output $name)).Hash -ne (Get-FileHash -LiteralPath (Join-Path $GameDirectory $name)).Hash) { throw "Не совпадает установленный файл $name." }
        }
    } catch {
        Write-Warning "Не удалось завершить установку. Восстанавливаем файлы из $backup"
        foreach ($name in $files) { Copy-Item -LiteralPath (Join-Path $backup $name) -Destination (Join-Path $GameDirectory $name) -Force }
        throw
    }
    Write-Host "Готово! Выберите английский язык текста в игре. Резервная копия: $backup" -ForegroundColor Green
} catch {
    Write-Host "Ошибка: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
