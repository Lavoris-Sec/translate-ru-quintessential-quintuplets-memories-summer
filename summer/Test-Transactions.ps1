# Exercise the real replacement and recovery code with ten small files, never Steam.
$ErrorActionPreference='Stop'
. "$PSScriptRoot/Installer.Common.ps1"
. "$PSScriptRoot/Diagnostic.ps1"
$repo=Split-Path $PSScriptRoot -Parent
$root=Join-Path ([IO.Path]::GetTempPath()) ('SummerFixture-'+[guid]::NewGuid().ToString('N'))
$Workspace=$root
$GameDirectory="$root/game"
$state="$root/state"
$original="$root/stock"
$output="$root/translated"
$arialDir="$root/arial"
$notoDir="$root/noto"
$logRoot="$root/log"
$report="$root/results.txt"
$bytes=200
$names=(Read-JsonFile "$repo/game-version.json").files.name
function Initialize-Metrics {}
function Show-Result($s){Write-Host $s}
function Add-ReportLine($s){Add-Content $report $s}
function Invoke-GameCheck($n,$title){
    if($cancel -and $n -eq '3'){return 'Отмена'}
    if($n -in '6','7','8' -or $n -like '9.*'){return 'Да'}
    return 'Нет'
}
function New-MessageConfig($id,$rows){return $notoDir}
try{
    foreach($d in @($GameDirectory,$state,$original,$output,$arialDir,$notoDir,$logRoot)){
        [void][IO.Directory]::CreateDirectory($d)
        foreach($n in $names){Set-Content "$d/$n" "$d-$n"}
    }
    $version=@{files=Get-FileState $original $names}
    $before=Get-FileState $GameDirectory $names
    Save-JsonFile @{version='1.0.1';files=$before;gameDirectory=$GameDirectory} "$state/installed.json"
    foreach($cancel in $true,$false){
        $run="$root/run-$cancel"
        Invoke-Diagnostic
        $after=Read-JsonFile "$state/installed.json"
        if($cancel){
            Assert-FileState $GameDirectory $before
            if($after.version -ne '1.0.1'){throw 'Previous version lost'}
        }else{
            if($after.version -ne 'TEST7'){throw 'TEST7 was not selected'}
            foreach($n in $names){
                $d=if($n -match '^(scenario|motion|image)_'){$output}else{$original}
                Assert-Hash "$GameDirectory/$n" (Get-Sha "$d/$n")
            }
        }
        Assert-FileState $original $version.files
    }
    'PASS cancel, previous version, selection, original hashes'
}finally{
    if((Split-Path $root -Leaf) -match '^SummerFixture-[a-f0-9]{32}$' -and (Split-Path $root -Parent) -eq [IO.Path]::GetTempPath().TrimEnd('\','/')){
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
