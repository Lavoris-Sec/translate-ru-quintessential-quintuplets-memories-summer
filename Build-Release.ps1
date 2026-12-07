param(
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'dist'),
    [string]$InnoCompiler,
    [string]$SigningCertificateThumbprint,
    [string]$SignTool,
    [string]$TimestampUrl = 'http://timestamp.digicert.com'
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'scripts/Installer.Common.ps1')
if ($PSBoundParameters.ContainsKey('SigningCertificateThumbprint')) {
    $SigningCertificateThumbprint = $SigningCertificateThumbprint -replace '\s',''
    if ($SigningCertificateThumbprint -notmatch '^[a-fA-F0-9]{40}$') { throw 'Укажите 40 шестнадцатеричных символов отпечатка сертификата подписи кода.' }
    $certificatePath = "Cert:\CurrentUser\My\$SigningCertificateThumbprint"
    if (-not (Test-Path -LiteralPath $certificatePath)) { throw 'Сертификат не найден в личном хранилище текущего пользователя.' }
    $certificate = Get-Item -LiteralPath $certificatePath
    if (-not $certificate.HasPrivateKey) { throw 'У сертификата нет доступного закрытого ключа.' }
    if ($SignTool) { $SignTool = (Resolve-Path -LiteralPath $SignTool).Path }
    else {
        $command = Get-Command signtool.exe -CommandType Application -ErrorAction SilentlyContinue
        if (-not $command) { throw 'Не найден signtool.exe. Установите Windows SDK и передайте путь через -SignTool.' }
        $SignTool = $command.Source
    }
} elseif ($PSBoundParameters.ContainsKey('SignTool') -or $PSBoundParameters.ContainsKey('TimestampUrl')) {
    throw 'Для параметров подписи укажите -SigningCertificateThumbprint.'
}
$InnoCompiler = & (Join-Path $PSScriptRoot 'scripts/Find-InnoCompiler.ps1') -InnoCompiler $InnoCompiler
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
$version=(Read-JsonFile (Join-Path $PSScriptRoot 'version.json')).version
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Версия должна иметь формат X.Y.Z.' }
$files=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($name in 'Bootstrap.ps1','dependencies.json','game-version.json','version.json','assets/ending-credit.png') { [void]$files.Add($name) }
foreach ($name in 'Installer.Common','Dependency.Tools','Archive.Tools','Install-Russian','Restore-Original','Apply-AllTranslations','Apply-TranslationCatalog','Apply-Graphics','Add-EndingCredit') {
    [void]$files.Add("scripts/$name.ps1")
}
$manifest=Read-JsonFile (Join-Path $PSScriptRoot 'translation/goto01-apply-manifest.json')
foreach ($name in @($manifest.catalogs)+@($manifest.interfaceCatalogs)) {
    if ($name -notmatch '^(scenes|system)/[a-z0-9_]+\.json$') { throw "Недопустимый путь каталога: $name" }
    [void]$files.Add('translation/'+$name)
}
foreach ($name in 'goto01-apply-manifest.json','graphics-manifest.json','ending-credit.json') { [void]$files.Add('translation/'+$name) }
$graphics=Read-JsonFile (Join-Path $PSScriptRoot 'translation/graphics-manifest.json')
foreach ($texture in $graphics.textures) {
    foreach ($operation in $texture.operations) {
        if ($operation.asset -notmatch '^assets/graphics/[a-f0-9]{24}\.png$') { throw "Недопустимый путь надписи: $($operation.asset)" }
        [void]$files.Add($operation.asset)
    }
}
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$stage=Join-Path $OutputDirectory ('package-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
$records=@()
foreach ($name in $files | Sort-Object) {
    if ($name -match '(^/|^\\|^[A-Za-z]:|(^|[/\\])\.\.([/\\]|$))' -or $name -match '\.(bin|psb|psb\.m|webm|ttf|exe|dll)$') { throw "Недопустимый файл пакета: $name" }
    $source=Join-Path $PSScriptRoot $name
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Не найден файл пакета: $name" }
    if ($name.EndsWith('.ps1')) {
        $bytes=[IO.File]::ReadAllBytes($source)
        if ($bytes.Length -lt 3 -or $bytes[0] -ne 239 -or $bytes[1] -ne 187 -or $bytes[2] -ne 191) { throw "PowerShell-файл должен быть UTF-8 с BOM: $name" }
    }
    $destination=Join-Path $stage $name
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Copy-Item -LiteralPath $source -Destination $destination
    $records+=@{path=$name;sha256=(Get-Sha $source)}
}
# Keep the wizard pages and the online instructions in sync.
$readme = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'README.md') -Raw -Encoding utf8
$pages = [ordered]@{'Before'='setup-before';'Checklist'='setup-after'}
New-Item -ItemType Directory -Path (Join-Path $stage 'installer') | Out-Null
foreach ($page in $pages.GetEnumerator()) {
    $pattern = '(?s)<!-- '+$page.Value+' -->\s*(.*?)\s*<!-- /'+$page.Value+' -->'
    $blocks = [regex]::Matches($readme,$pattern)
    if ($blocks.Count -ne 1 -or -not $blocks[0].Groups[1].Value.Trim()) {
        throw "В README нужен один непустой блок $($page.Value)."
    }
    $name = "installer/$($page.Key).txt"
    $destination = Join-Path $stage $name
    $plainText = $blocks[0].Groups[1].Value.Replace([string][char]96,'') -replace '\r?\n', [Environment]::NewLine
    [IO.File]::WriteAllText($destination,$plainText+[Environment]::NewLine,[Text.UTF8Encoding]::new($true))
    $records += @{path=$name;sha256=(Get-Sha $destination)}
}
Save-JsonFile @{version=$version;files=$records} (Join-Path $stage 'package-files.json')
$buildOutput=Join-Path $OutputDirectory ([IO.Path]::GetFileName($stage)+'-compiled')
New-Item -ItemType Directory -Path $buildOutput | Out-Null
& $InnoCompiler '/Qp' "/DPayloadDir=$stage" "/DReleaseDir=$buildOutput" "/DPatchVersion=$version" (Join-Path $PSScriptRoot 'Setup.iss')
if ($LASTEXITCODE -ne 0) { throw "ISCC завершился с кодом $LASTEXITCODE." }
$name='QQ-Memories-RU-Setup.exe'
$compiled=Join-Path $buildOutput $name
if (-not (Test-Path -LiteralPath $compiled -PathType Leaf)) { throw 'ISCC не создал установщик.' }
if ($SigningCertificateThumbprint) {
    & $SignTool sign /sha1 $SigningCertificateThumbprint /fd SHA256 /tr $TimestampUrl /td SHA256 $compiled
    if ($LASTEXITCODE -ne 0) { throw "SignTool не подписал установщик (код $LASTEXITCODE)." }
    & $SignTool verify /pa /v $compiled
    if ($LASTEXITCODE -ne 0) { throw "SignTool не подтвердил подпись (код $LASTEXITCODE)." }
    $signature = Get-AuthenticodeSignature -LiteralPath $compiled
    if ($signature.Status -ne 'Valid' -or
        $signature.SignerCertificate.Thumbprint -ne $SigningCertificateThumbprint -or
        -not $signature.TimeStamperCertificate) {
        throw 'Подпись, сертификат издателя или метка времени не прошли проверку.'
    }
    Write-Host "Проверенная подпись: $($signature.SignerCertificate.Subject)"
}
$exe=Join-Path $OutputDirectory $name
Move-Item -LiteralPath $compiled -Destination $exe -Force
Remove-Item -LiteralPath $buildOutput
$digest=Get-Sha $exe
[IO.File]::WriteAllText("$exe.sha256","$digest  $name"+[Environment]::NewLine)
$resolved=[IO.Path]::GetFullPath($stage);$allowed=[IO.Path]::GetFullPath($OutputDirectory).TrimEnd('\')+'\'
if (-not $resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)) { throw 'Небезопасный путь временной папки.' }
Remove-Item -LiteralPath $resolved -Recurse -Force
Write-Host "Собран установщик: $exe"
Write-Host "SHA-256: $digest"
Write-Host 'Публикация не выполнялась.'
