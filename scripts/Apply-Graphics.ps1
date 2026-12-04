param(
    [Parameter(Mandatory)][string]$SourceRoot,
    [switch]$VerifyOnly,
    [ValidateSet('All','Motion')][string]$Scope = 'All',
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot)
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not ('PatchPixels' -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing.Common,System.Drawing.Primitives,System.Security.Cryptography -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
public static class PatchPixels {
    public static string Digest(Bitmap bitmap) {
        var rect = new Rectangle(0, 0, bitmap.Width, bitmap.Height);
        var bits = bitmap.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try {
            byte[] data = new byte[bitmap.Width * bitmap.Height * 4];
            for (int y=0; y<bitmap.Height; y++) {
                int offset=y*bitmap.Width*4;
                Marshal.Copy(IntPtr.Add(bits.Scan0,y*bits.Stride),data,offset,bitmap.Width*4);
                for(int x=offset;x<offset+bitmap.Width*4;x+=4) {
                    byte b=data[x];data[x]=data[x+2];data[x+2]=b;
                    if(data[x+3]==0) data[x]=data[x+1]=data[x+2]=0;
                }
            }
            using(var sha=SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "").ToLowerInvariant();
        } finally { bitmap.UnlockBits(bits); }
    }
    public static void Paste(Bitmap target, Bitmap overlay, int x, int y) {
        if(x<0 || y<0 || x+overlay.Width>target.Width || y+overlay.Height>target.Height)
            throw new ArgumentException("Overlay exceeds texture bounds");
        var sourceBits=overlay.LockBits(new Rectangle(0,0,overlay.Width,overlay.Height),ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
        var destBits=target.LockBits(new Rectangle(x,y,overlay.Width,overlay.Height),ImageLockMode.WriteOnly,PixelFormat.Format32bppArgb);
        try {
            var row=new byte[overlay.Width*4];
            for(int i=0;i<overlay.Height;i++) {
                Marshal.Copy(IntPtr.Add(sourceBits.Scan0,i*sourceBits.Stride),row,0,row.Length);
                Marshal.Copy(row,0,IntPtr.Add(destBits.Scan0,i*destBits.Stride),row.Length);
            }
        } finally { target.UnlockBits(destBits);overlay.UnlockBits(sourceBits); }
    }
}
'@
}
$manifest = Get-Content -LiteralPath (Join-Path $RepositoryRoot 'translation/graphics-manifest.json') -Raw -Encoding utf8 | ConvertFrom-Json
$textures = @($manifest.textures | Where-Object { $Scope -eq 'All' -or $_.archive -eq 'motion' })
foreach ($texture in $textures) {
    $path = Join-Path $SourceRoot "$($texture.archive)/$($texture.archive)/$($texture.resource)"
    $bitmap = [System.Drawing.Bitmap]::new($path)
    try {
        if ($bitmap.Width -ne $texture.size[0] -or $bitmap.Height -ne $texture.size[1]) { throw "Неверный размер текстуры: $($texture.resource)" }
        $wanted = if ($VerifyOnly) { $texture.resultPixelSha256 } else { $texture.sourcePixelSha256 }
        if ([PatchPixels]::Digest($bitmap) -ne $wanted) { throw "Текстура не совпадает с проверенной версией: $($texture.resource)" }
        if (-not $VerifyOnly) {
            foreach ($operation in $texture.operations) {
                $overlay = [System.Drawing.Bitmap]::new((Join-Path $RepositoryRoot $operation.asset))
                try {
                    if ($overlay.Width -ne $operation.rect[2] -or $overlay.Height -ne $operation.rect[3]) { throw "Неверный размер надписи: $($operation.asset)" }
                    [PatchPixels]::Paste($bitmap, $overlay, $operation.rect[0], $operation.rect[1])
                } finally { $overlay.Dispose() }
            }
            if ([PatchPixels]::Digest($bitmap) -ne $texture.resultPixelSha256) { throw "Ошибка наложения надписей: $($texture.resource)" }
            $bitmap.Save("$path.new.png", [System.Drawing.Imaging.ImageFormat]::Png)
        }
    } finally { $bitmap.Dispose() }
    if (-not $VerifyOnly) { Move-Item -LiteralPath "$path.new.png" -Destination $path -Force }
}
$option = Join-Path $SourceRoot 'motion/motion/option.psb.m.json'
$doc = Get-Content -LiteralPath $option -Raw -Encoding utf8 | ConvertFrom-Json
$samples = @($doc.motioninfo | Where-Object { $_ -is [pscustomobject] -and $_.type -eq 'text' -and $_.name -eq 'text' })
if ($samples.Count -ne 1) { throw 'Не найден образец текста в настройках.' }
if ($VerifyOnly) {
    if ($samples[0].text[0][1] -ne $manifest.dynamicText.value) { throw 'Образец текста не переведён.' }
} else {
    $samples[0].text[0][1] = $manifest.dynamicText.value
    $doc | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $option -Encoding utf8BOM
}
Write-Host "Графика проверена: $($textures.Count) текстур."
