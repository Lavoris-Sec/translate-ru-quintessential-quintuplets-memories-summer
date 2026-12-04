function Get-PortableDependency($Dependency,[string]$Name,[string]$Root) {
    $cache = Join-Path $Root 'downloads'
    $tools = Join-Path $Root 'tools'
    New-Item -ItemType Directory -Force -Path $cache,$tools | Out-Null
    $zip = Join-Path $cache "$Name-$($Dependency.version).zip"
    if (-not (Test-Path -LiteralPath $zip)) {
        Write-Host "Загрузка: $($Dependency.url)"
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        try {
            for ($attempt = 1; $attempt -le 3; $attempt++) {
                try {
                    Invoke-WebRequest -UseBasicParsing -Uri $Dependency.url -OutFile "$zip.partial" -TimeoutSec 300
                    break
                } catch {
                    if (Test-Path -LiteralPath "$zip.partial") { Remove-Item -LiteralPath "$zip.partial" }
                    if ($attempt -eq 3) { throw }
                    Write-Warning "Сбой загрузки. Повторная попытка $($attempt+1) из 3."
                    Start-Sleep -Seconds $attempt
                }
            }
            Assert-Hash "$zip.partial" $Dependency.sha256
            Move-Item -LiteralPath "$zip.partial" -Destination $zip
        } finally { if (Test-Path -LiteralPath "$zip.partial") { Remove-Item -LiteralPath "$zip.partial" } }
    }
    Assert-Hash $zip $Dependency.sha256
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $destination = Join-Path $tools "$Name-$($Dependency.version)"
    $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $prefix = [IO.Path]::GetFullPath($destination).TrimEnd('\')+'\'
        foreach ($entry in $archive.Entries) {
            $path = [IO.Path]::GetFullPath((Join-Path $destination $entry.FullName))
            if (-not $path.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Небезопасный путь внутри архива зависимости.' }
        }
        if (-not (Test-Path -LiteralPath $destination)) { [IO.Compression.ZipFile]::ExtractToDirectory($zip,$destination) }
        foreach ($entry in $archive.Entries | Where-Object { $_.Name }) {
            $stream=$entry.Open();$sha=[Security.Cryptography.SHA256]::Create()
            try { $expected=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
            finally { $stream.Dispose();$sha.Dispose() }
            Assert-Hash (Join-Path $destination $entry.FullName) $expected
        }
    } finally { $archive.Dispose() }
    $executables = @(Get-ChildItem -LiteralPath $destination -Recurse -File -Filter $Dependency.executable)
    if ($executables.Count -ne 1) { throw "Не удалось найти программу $($Dependency.executable) в официальном архиве." }
    return $executables[0].FullName
}
