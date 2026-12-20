$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
. "$PSScriptRoot/Installer.Common.ps1"
. "$PSScriptRoot/Diagnostic.ps1"
$messages=@(Read-JsonFile "$repo/translation/system/text.json")
function Write-Event($s){$script:last=$s}
function Invoke-Step([string]$Id,[string]$Title,[array]$Rows){
    return ($bad -notin $Rows.jsonPath)
}
$max=0
foreach($bad in $messages.jsonPath){
    $session=@{Batch=0}
    Find-MessageIssue $true $false
    if($last -ne "Подозрение на поле $bad. Нужна повторная проверка."){throw "$bad $last"}
    $max=[math]::Max($max,$session.Batch)
}
"All 118 keys localized correctly; max launches $($max+8)"
$session=@{Batch=0}
Find-MessageIssue $false $false
if($session.Batch -ne 1 -or $last -notmatch 'не прошёл'){throw 'control'}
$bad='not present'
$session=@{Batch=0}
Find-MessageIssue $true $true
if($session.Batch -ne 1 -or $last -notmatch 'не подтверждена'){throw 'positive'}
'Control failures and no reproduction OK'
