param([string]$InnoCompiler)
if ($InnoCompiler) { return (Resolve-Path -LiteralPath $InnoCompiler).Path }
$command = Get-Command ISCC.exe -ErrorAction SilentlyContinue
if ($command) { return $command.Source }
$roots = @(${env:ProgramFiles(x86)}, $env:ProgramFiles, (Join-Path $env:LOCALAPPDATA 'Programs')) | Where-Object { $_ }
foreach ($root in $roots) {
    foreach ($major in 7,6) {
        $candidate = Join-Path $root "Inno Setup $major/ISCC.exe"
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
}
throw 'Не найден ISCC.exe. Установите Inno Setup или передайте -InnoCompiler.'
