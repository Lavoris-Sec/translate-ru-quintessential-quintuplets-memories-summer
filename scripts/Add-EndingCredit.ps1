param([Parameter(Mandatory)][string]$SourceRoot, [switch]$VerifyOnly)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$plan = Get-Content -LiteralPath (Join-Path $repo 'translation/ending-credit.json') -Raw -Encoding utf8 | ConvertFrom-Json
$count = 0
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $SourceRoot 'scenario/scenario') -Filter '*.txt.scn.m.json') {
    $doc = Get-Content -LiteralPath $file.FullName -Raw -Encoding utf8 | ConvertFrom-Json
    $changed = $false
    foreach ($scene in $doc.scenes) {
        $lines = [System.Collections.Generic.List[object]]::new()
        for ($i=0; $i -lt $scene.lines.Count; $i++) {
            $line = $scene.lines[$i]
            $lines.Add($line)
            if ($line -is [array] -and $line.Count -eq 3 -and $line[0] -eq 'sysmovie' -and $line[1] -eq 'storage' -and $line[2] -eq 'ed') {
                $count++
                if ($VerifyOnly) {
                    if ($i+3 -ge $scene.lines.Count -or $scene.lines[$i+1][0] -ne 'envupdate' -or
                        $scene.lines[$i+1][2][0][1] -ne 'ru_credit' -or $scene.lines[$i+2][2] -ne '4000' -or
                        $scene.lines[$i+3][2][0][0] -ne 'del' -or $scene.lines[$i+3][2][0][1] -ne 'ru_credit') {
                        throw "Не прошла проверка карточки титров: $($file.Name)"
                    }
                } else {
                    if ($i+1 -lt $scene.lines.Count -and ($scene.lines[$i+1] | ConvertTo-Json -Depth 30 -Compress) -match 'ru_credit') { throw 'Карточка уже добавлена. Нужен чистый исходник.' }
                    foreach ($command in $plan.commands) { $lines.Add($command) }
                    $changed = $true
                }
            }
        }
        if (-not $VerifyOnly) { $scene.lines = $lines.ToArray() }
    }
    if ($changed) { $doc | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $file.FullName -Encoding utf8BOM }
}
if ($count -ne $plan.expectedOccurrences) { throw "Ожидалось $($plan.expectedOccurrences) финальных роликов, найдено $count." }
if ($VerifyOnly) {
    Add-Type -AssemblyName System.Drawing
    foreach ($name in 'ru_credit','ru_credit_en') {
        $bitmap = [System.Drawing.Bitmap]::new((Join-Path $SourceRoot "image/image/$name.psb.m/$name.png"))
        try { if ([PatchPixels]::Digest($bitmap) -ne $plan.pixelSha256) { throw 'Изображение титров повреждено.' } }
        finally { $bitmap.Dispose() }
    }
} else {
    $imageRoot = Join-Path $SourceRoot 'image/image'
    $infoPath = Join-Path $SourceRoot 'image/image_info.psb.m.json'
    $info = Get-Content -LiteralPath $infoPath -Raw -Encoding utf8 | ConvertFrom-Json
    foreach ($name in 'ru_credit','ru_credit_en') {
        $dir = Join-Path $imageRoot "$name.psb.m"
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        Copy-Item -LiteralPath (Join-Path $repo $plan.asset) -Destination (Join-Path $dir "$name.png")
        $doc = @{id='image';imageList=@(@{height=1080;width=1920;label=$name;texture=@(@{height=2048.0;width=2048.0;left=0.0;top=0.0;image=@{height=2048;width=2048;pixel='#resource#0';truncated_height=2048;truncated_width=2048;type='RGBA8'}})});label='';spec='win';version=1.0}
        $resx = @{PsbVersion=4;PsbType='Tachie';Platform='win';CryptKey=$null;ExternalTextures=$false;Context=@{MdfKeyLength=131;FileName="$name.psb.m";MdfKey="523aad2de7132$name.psb.m";PsbZlibFastCompress=$false;PsbShellType='MDF'};Resources=@{'0'="$name.psb.m/$name.png"}}
        $doc | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $imageRoot "$name.psb.m.json") -Encoding utf8BOM
        $resx | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $imageRoot "$name.psb.m.resx.json") -Encoding utf8BOM
        $info.file_info | Add-Member -NotePropertyName $name -NotePropertyValue @(0,0) -Force
    }
    $info | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $infoPath -Encoding utf8BOM
}
Write-Host "Карточка после титров: $count мест воспроизведения."
