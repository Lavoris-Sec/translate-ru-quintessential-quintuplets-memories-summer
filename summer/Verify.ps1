param([string]$Path)
$ErrorActionPreference='Stop'
$doc=Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json
$key=[Security.Cryptography.RSA]::Create()
try{
 $key.FromXmlString([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'public.xml')))
 if(!$key.VerifyData([Convert]::FromBase64String($doc.payload),[Convert]::FromBase64String($doc.signature),[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){throw 'Invalid signature'}
}finally{$key.Dispose()}
