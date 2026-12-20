function Invoke-FreeMote([string]$Executable,[string[]]$Arguments,[string]$Directory,[string]$Log) {
    Push-Location -LiteralPath $Directory
    try { & $Executable @Arguments *> $Log; $code=$LASTEXITCODE }
    finally { Pop-Location }
    if ($code -ne 0 -or (Select-String -LiteralPath $Log -Pattern '^[\w.]+Exception:','^\[ERROR\]','^Error:' -Quiet)) { throw "Ошибка FreeMote. Подробности: $Log" }
}
function Expand-GameArchive([string]$Name,[string]$InputDirectory,[string]$Destination,[string]$Decompiler,[string]$LogRoot,[string]$RepositoryRoot) {
    New-Item -ItemType Directory -Force -Path $Destination,$LogRoot | Out-Null
    $args=@('info-psb','-k','523aad2de7132','-l','131',(Join-Path $InputDirectory "${Name}_info.psb.m"),'-o',(Join-Path $Destination $Name))
    if ($Name -ne 'image') { $args+='-a' }
    Invoke-FreeMote $Decompiler $args $Destination (Join-Path $LogRoot "extract-$Name.log")
    if ($Name -eq 'image') {
        $manifest=Read-JsonFile (Join-Path $RepositoryRoot 'translation/graphics-manifest.json')
        $resources=@($manifest.textures | Where-Object archive -eq image | ForEach-Object { ($_.resource -split '/')[0] } | Sort-Object -Unique)
        $packed=Join-Path $Destination 'image-selected'
        New-Item -ItemType Directory -Force -Path $packed | Out-Null
        foreach ($extra in 'ru_credit.psb.m','ru_credit_en.psb.m') { if (Test-Path -LiteralPath (Join-Path $Destination "image/image/$extra")) { $resources+=$extra } }
        $inputs=@()
        foreach ($resource in $resources) {
            $input=Join-Path $Destination "image/image/$resource"
            if (-not (Test-Path -LiteralPath $input -PathType Leaf)) { throw "Нет графического ресурса $resource" }
            Move-Item -LiteralPath $input -Destination (Join-Path $packed $resource)
            $inputs+=Join-Path $packed $resource
        }
        Invoke-FreeMote $Decompiler ($inputs+@('-o',(Join-Path $Destination 'image/image'))) $Destination (Join-Path $LogRoot 'extract-selected-images.log')
        foreach ($resource in $resources) { if (-not (Test-Path -LiteralPath (Join-Path $Destination "image/image/$resource.json"))) { throw "Не распакован ресурс $resource" } }
    }
}
function Initialize-JsonComparison {
    if ('PatchJson' -as [type]) { return }
    Add-Type -ReferencedAssemblies System.Text.Json,System.Runtime,System.Memory -TypeDefinition @'
using System;
using System.Text.Json;
public static class PatchJson {
 public static bool Equal(string a,string b) {
  using(var x=JsonDocument.Parse(a))using(var y=JsonDocument.Parse(b))return Compare(x.RootElement,y.RootElement);
 }
 static bool Compare(JsonElement a,JsonElement b) {
  if(a.ValueKind!=b.ValueKind)return false;
  switch(a.ValueKind) {
   case JsonValueKind.Object:
    int count=0,other=0;
    foreach(var p in a.EnumerateObject()) {
     JsonElement value;
     if(!b.TryGetProperty(p.Name,out value)||!Compare(p.Value,value))return false;
     count++;
    }
    foreach(var p in b.EnumerateObject())other++;
    return count==other;
   case JsonValueKind.Array:
    if(a.GetArrayLength()!=b.GetArrayLength())return false;
    for(int i=0;i<a.GetArrayLength();i++)if(!Compare(a[i],b[i]))return false;
    return true;
   case JsonValueKind.Number:
    double x=a.GetDouble(),y=b.GetDouble();
    return x==y || ((x!=Math.Truncate(x)||y!=Math.Truncate(y))&&(float)x==(float)y);
   case JsonValueKind.String:return a.GetString()==b.GetString();
   default:return a.GetRawText()==b.GetRawText();
  }
 }
}
'@
}
function Save-ImageBaselineAndReleaseFiles([string]$Source,[string]$ManifestPath) {
    # FreeMote expands unchanged image entries as binary PSBs. Keep their hashes
    # for the round-trip rather than retaining both expanded archives at once.
    $imageDirectory = Get-Item -LiteralPath (Join-Path $Source 'image/image')
    if ($imageDirectory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Папка распаковки изображений перенаправлена.' }
    $files = @(Get-ChildItem -LiteralPath $imageDirectory.FullName -File -Filter '*.psb.m')
    if (-not $files.Count) { throw 'Не найдены исходные двоичные ресурсы изображений.' }
    foreach ($file in $files) {
        if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Ресурс изображений перенаправлен: $($file.Name)" }
    }
    $records = Get-FileState $imageDirectory.FullName @($files.Name)
    Save-JsonFile @{files=$records} $ManifestPath
    foreach ($file in $files) { Remove-Item -LiteralPath $file.FullName -ErrorAction Stop }
}
function Test-ArchiveRoundtrip([string]$Source,[string]$Verify,$ImageBaseline,$Archives=@('scenario','config','font','motion','image')) {
    Initialize-JsonComparison
    $checked=0
    foreach ($archive in $Archives) {
        $base=Join-Path $Source "$archive/$archive";$target=Join-Path $Verify "$archive/$archive"
        foreach ($file in Get-ChildItem -LiteralPath $base -File) {
            if ($file.Name.EndsWith('.resx.json')) { continue }
            $other=Join-Path $target $file.Name
            if (-not (Test-Path -LiteralPath $other)) { throw "В собранном архиве отсутствует $archive/$($file.Name)" }
            if ($file.Extension -eq '.json') {
                if (-not [PatchJson]::Equal([IO.File]::ReadAllText($file.FullName),[IO.File]::ReadAllText($other))) { throw "Изменились данные после сборки: $archive/$($file.Name)" }
            } else { Assert-Hash $other (Get-Sha $file.FullName) }
            $checked++
        }
    }
    if ($ImageBaseline) {
        $imageDirectory = Join-Path $Verify 'image/image'
        $actualCount = @(Get-ChildItem -LiteralPath $imageDirectory -File -Filter '*.psb.m').Count
        if ($actualCount -ne @($ImageBaseline.files).Count) { throw 'Изменился состав двоичных ресурсов в архиве изображений.' }
        Assert-FileState $imageDirectory $ImageBaseline.files
        $checked += $actualCount
    }
    Write-Host "После распаковки проверено ресурсов: $checked"
}
