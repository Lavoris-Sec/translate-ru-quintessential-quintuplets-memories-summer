function New-FontVariants {
    $source=Join-Path $run 'fonts'
    $verify=Join-Path $run 'fonts-verify'
    New-Item -ItemType Directory -Path $source,$verify,$arialDir,$notoDir | Out-Null
    Copy-Item -LiteralPath "$template/config" -Destination $source -Recurse
    Expand-GameArchive font $original $source $decompiler "$logRoot/fonts" $repo
    & "$PSScriptRoot/Apply-TranslationCatalog.ps1" -ScenarioRoot $source -CatalogPath "$repo/translation/system/text.json" 6>$null
    $font=Join-Path $env:WINDIR 'Fonts/arial.ttf'
    $fontInfo=Join-Path $source 'font/font_info.psb.m.json';$fontDoc=Read-JsonFile $fontInfo
    Copy-Item -LiteralPath $font -Destination (Join-Path $source 'font/font/textru.ttf.m')
    $fontDoc.file_info | Add-Member -NotePropertyName 'textru.ttf.m' -NotePropertyValue @(0,(Get-Item -LiteralPath $font).Length) -Force
    Save-JsonFile $fontDoc $fontInfo
    $stock=Join-Path $run 'stock'
    New-Item -ItemType Directory -Path $stock | Out-Null
    foreach($name in 'init','language'){Copy-Item -LiteralPath "$source/config/config/$name.psb.m.json" -Destination $stock}
    $initPath=Join-Path $source 'config/config/init.psb.m.json';$init=Read-JsonFile $initPath
    $init.fontList=@($init.fontList | Where-Object { $_ -is [string] -or $_.face -ne 'textru' })+@([pscustomobject]@{face='textru';file='textru.ttf'})
    Save-JsonFile $init $initPath
    $languagePath=Join-Path $source 'config/config/language.psb.m.json';$languages=Read-JsonFile $languagePath
    $english=@($languages | Where-Object prefix -eq en)
    if ($english.Count -ne 1) { throw 'Не удалось определить английский языковой слот.' }
    if (-not $english[0].facemap) { $english[0] | Add-Member -NotePropertyName facemap -NotePropertyValue ([pscustomobject]@{}) }
    $english[0].facemap | Add-Member -NotePropertyName text -NotePropertyValue textru -Force
    Save-JsonFile $languages $languagePath
    foreach ($archive in 'config','font') {
        Write-Host "Сборка: $archive"
        Invoke-FreeMote $builder @('info-psb',(Join-Path $source "$archive/${archive}_info.psb.m.json")) $arialDir (Join-Path $logRoot "arial-$archive.log")
    }
    foreach ($archive in 'config','font') {
        Write-Host "Проверка собранного архива: $archive"
        Expand-GameArchive $archive $arialDir $verify $decompiler (Join-Path $logRoot 'verify') $repo
    }
    Test-ArchiveRoundtrip $source $verify $null @('config','font')


    Assert-Hash (Join-Path $verify 'font/font/textru.ttf.m') (Get-Sha $font)
    $extra=$notoDir
    $check=Join-Path $run 'check'
    New-Item -ItemType Directory -Path $check | Out-Null
    foreach($name in 'init','language'){Copy-Item -LiteralPath "$stock/$name.psb.m.json" -Destination "$source/config/config" -Force}
    Copy-Item -LiteralPath $noto -Destination "$source/font/font/textru.ttf.m" -Force
    $fontDoc.file_info.'textru.ttf.m'=@(0,(Get-Item -LiteralPath $noto).Length)
    Save-JsonFile $fontDoc $fontInfo
    foreach($archive in 'config','font'){
        Write-Host "Подготовка второго варианта: $archive"
        Invoke-FreeMote $builder @('info-psb',"$source/$archive/$($archive)_info.psb.m.json") $extra "$logRoot/extra-$archive.log"
        Expand-GameArchive $archive $extra $check $decompiler "$logRoot/extra" $repo
    }
    Test-ArchiveRoundtrip $source $check $null @('config','font')
    Assert-Hash "$check/font/font/textru.ttf.m" $fontSpec.sha256
}
