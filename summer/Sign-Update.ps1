param([Parameter(Mandatory)][string]$InputFile,[Parameter(Mandatory)][string]$OutputFile,[switch]$Initialize)
$ErrorActionPreference='Stop'
$keyName='Lavoris-Sec-Goto01-Updates-v1'
$public=Join-Path $PSScriptRoot 'public.xml'
if(![Security.Cryptography.CngKey]::Exists($keyName)){
 if(!$Initialize -or (Test-Path $public)){throw 'Signing key unavailable on this Windows account.'}
 $options=[Security.Cryptography.CngKeyCreationParameters]::new()
 $options.ExportPolicy=[Security.Cryptography.CngExportPolicies]::None
 $options.Parameters.Add([Security.Cryptography.CngProperty]::new('Length',[BitConverter]::GetBytes(3072),0))
 $key=[Security.Cryptography.CngKey]::Create([Security.Cryptography.CngAlgorithm]::Rsa,$keyName,$options)
}else{$key=[Security.Cryptography.CngKey]::Open($keyName)}
$rsa=[Security.Cryptography.RSACng]::new($key)
try{
 $xml=$rsa.ToXmlString($false)
 if(!(Test-Path $public) -and $Initialize){[IO.File]::WriteAllText($public,$xml)}
 if($xml -cne [IO.File]::ReadAllText($public).Trim()){throw 'Public key mismatch'}
 $data=[IO.File]::ReadAllBytes($InputFile)
 $sig=$rsa.SignData($data,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
 $doc=@{payload=[Convert]::ToBase64String($data);signature=[Convert]::ToBase64String($sig)}
 [IO.File]::WriteAllText($OutputFile,($doc | ConvertTo-Json -Compress))
}finally{$rsa.Dispose();$key.Dispose()}
