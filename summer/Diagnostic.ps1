function Write-Event([string]$Line) {
    $entry = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Line"
    Add-ReportLine $entry
    Write-Host $entry
}
function Set-Variant([string]$Number,[string]$ConfigDir) {
    Assert-GameClosed
    $label = if($Number -eq 'previous'){$priorVersion}else{"TEST$Number"}
    Write-Event "Подготовка $label"
    $records=@()
    $stage=Join-Path $run 'next'
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    $changed=@()
    $prev=if(Test-Path "$state/installed.json"){Read-JsonFile "$state/installed.json"}
    foreach($item in $version.files) {
        $key=$item.name.Split('_')[0]
        $dir=$original
        if($Number -eq 'previous'){
            if($catalog.ContainsKey("$saved/$($item.name)")){$dir=$saved}
        } elseif($Number -in '1','2','3','4','5','6'){
            switch($key){
                'scenario' {if($Number -in '1','2','3','6'){$dir=$output}}
                'config' {if($Number -in '1','2','3','4'){$dir=$arialDir}elseif($Number -eq '5'){$dir=$notoDir}}
                'font' {if($Number -in '1','2'){$dir=$arialDir}elseif($Number -in '3','4'){$dir=$notoDir}}
                'motion' {if($Number -eq '1'){$dir=$output}}
            }
        } elseif($Number -eq '7'){
            if($key -in 'scenario','motion','image'){$dir=$output}
        } elseif($key -eq 'config'){$dir=$ConfigDir}
        $dest = if ($dir -eq $original){$item}else{$catalog["$dir/$($item.name)"]}
        if(!$dest){throw "Нет проверенного файла $($item.name)"}
        $records+=$dest
        $current=Get-Sha (Join-Path $GameDirectory $item.name)
        $allowed=@($item.sha256)+@($prev.files|Where-Object name -eq $item.name|ForEach-Object sha256)
        if($current -notin $allowed){throw "Файл изменился извне: $($item.name)"}
        if($current -ne $dest.sha256){
            Copy-Item -LiteralPath (Join-Path $dir $item.name) -Destination $stage -Force
            $changed+=$dest
        }
    }
    if($changed.Count){
        Assert-ReplacementSpace $Workspace $GameDirectory $bytes ([long](($records|Measure-Object size -Maximum).Maximum))
        Install-FileSet $stage $GameDirectory $state $changed $label $records
    } else {
        Assert-FileState $GameDirectory $records
        Save-JsonFile @{version=$label;files=$records;gameDirectory=$GameDirectory} "$state/installed.json"
    }
    Save-JsonFile @{version=$label;files=$records;completed=(Get-Date).ToString('o')} "$logRoot/$label.json"
    foreach($row in $records){
        if($seen[$row.name] -ne $row.sha256){
            $kind=if($row.sha256 -in $version.files.sha256){'Steam'}else{'патч'}
            Add-ReportLine ('  {0,-21} {1,-6} SHA-256 {2}' -f $row.name,$kind,$row.sha256)
            $seen[$row.name]=$row.sha256
        }
    }
    Write-Event "$label установлен. Заменено файлов: $($changed.Count). Проверено: $($records.Count)."
}

function New-MessageConfig([string]$Id,[array]$Rows){
    $folder=Join-Path $run "batch-$Id"
    $dest=Join-Path $folder 'out'
    $roundtrip=Join-Path $folder 'verify'
    New-Item -ItemType Directory -Path $folder,$dest | Out-Null
    Copy-Item -LiteralPath "$template/config" -Destination $folder -Recurse
    Save-JsonFile $Rows "$folder/messages.json"
    & "$repo/scripts/Apply-TranslationCatalog.ps1" -ScenarioRoot $folder -CatalogPath "$folder/messages.json" 6>$null
    Invoke-FreeMote $builder @('info-psb',"$folder/config/config_info.psb.m.json") $dest "$logRoot/build-$Id.log"
    Expand-GameArchive config $dest $roundtrip $decompiler "$logRoot/verify-$Id" $repo
    Test-ArchiveRoundtrip $folder $roundtrip $null @('config')
    $actual=Read-JsonFile "$roundtrip/config/config/text.psb.m.json"
    $baseline=Read-JsonFile "$template/config/config/text.psb.m.json"
    $wanted=@{}
    foreach($row in $Rows){$wanted[$row.jsonPath]=$row.translation}
    foreach($row in $messages){
        if($row.jsonPath -notmatch '^\$\.([A-Za-z0-9_]+)\[1\]$'){throw 'Неожиданный ключ перевода.'}
        $key=$Matches[1]
        $expected=if($wanted.ContainsKey($row.jsonPath)){$wanted[$row.jsonPath]}else{$baseline.$key[1]}
        if($actual.$key[1] -cne $expected){throw "Ошибка проверки строки $key"}
    }
    foreach($row in (Get-FileState $dest @('config_info.psb.m','config_body.bin'))){$catalog["$dest/$($row.name)"]=$row}
    return $dest
}
function Invoke-Step([string]$Id,[string]$Title,[array]$Rows=@()){
    Add-ReportLine ''
    Add-ReportLine "============ TEST$Id ============"
    Write-Event "TEST$Id. $Title"
    $dir=$output
    if($Rows.Count){
        Add-ReportLine ('Поля: '+($Rows.jsonPath -join ', '))
        $dir=New-MessageConfig $Id $Rows
    }
    Set-Variant $Id $dir
    $answer=Invoke-GameCheck $Id $Title
    if($answer -notin 'Да','Нет','Отмена'){throw 'Неизвестный ответ.'}
    $session.Answers.Add("TEST$Id = $answer")
    Write-Event "TEST$Id. Ответ: $answer"
    if($answer -eq 'Отмена'){throw [OperationCanceledException]::new('Проверка отменена.')}
    return ($answer -eq 'Да')
}
function Test-Batch([array]$Rows,[string]$Title){
    if(!$Rows.Count){throw 'Пустая группа сообщений.'}
    $session.Batch++
    return Invoke-Step "9.$($session.Batch)" "$Title ($($Rows.Count) из $($messages.Count))" $Rows
}
function Find-MessageIssue([bool]$ControlOK,[bool]$FullOK){
    $startup=@($messages|Where-Object jsonPath -Match 'AUTOSAVE|STARTUP|GAMEDATA_NAME|MOVIE_OPEN|YESNO_CREATE_DATA|YESNO_INIT')
    if(!$ControlOK){
        $ok=Test-Batch $startup 'Сообщения при запуске'
        Write-Event "Контроль TEST8 не прошёл. Подгруппа запуска: $ok. Отдельная строка не установлена."
        return
    }
    if($FullOK){
        $ok=Test-Batch $startup 'Сообщения при запуске'
        Write-Event "Полный перевод сообщений загрузился. Подгруппа запуска: $ok. Стабильная причина не подтверждена."
        return
    }
    $pool=$messages
    $trial=$startup
    while($pool.Count -gt 1){
        if(Test-Batch $trial 'Проверка части сообщений'){
            $pool=@($pool|Where-Object jsonPath -notin $trial.jsonPath)
        }else{$pool=$trial}
        $trial=@($pool|Select-Object -First ([int][math]::Ceiling($pool.Count/2)))
    }
    $candidate=$pool[0].jsonPath
    $alone=Test-Batch $pool 'Контроль одной строки'
    $others=Test-Batch @($messages|Where-Object jsonPath -ne $candidate) 'Все строки, кроме проверяемой'
    Write-Event "Проверка $candidate. Меню с одной строкой: $alone. Без неё: $others."
    if(!$alone -and $others){Write-Event "Подозрение на поле $candidate. Нужна повторная проверка."}
    else{Write-Event 'Одна проблемная строка не подтверждена. Возможны несколько причин или сочетание полей.'}
}
function Invoke-Diagnostic {
    $catalog=@{}
    $saved="$run/before"
    $messages=@(Read-JsonFile "$repo/translation/system/text.json")
    if($messages.Count -ne 118 -or @($messages.jsonPath|Sort-Object -Unique).Count -ne 118){throw 'Неожиданный каталог системных сообщений.'}
    $session=@{Batch=0;Answers=[Collections.Generic.List[string]]::new()}
    $seen=@{}
    $finished=$false
    $changedGame=$false
    if(!$report){
        $report=Join-Path $Workspace ('logs/TEST-AUTO-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.txt')
        Write-SystemDetails
    }
    try {Initialize-Metrics}catch{Add-ReportLine 'Системные показатели недоступны.'}
    try {
        Assert-GameClosed
        Assert-KnownGame $GameDirectory $version $state
        $priorVersion='original'
        if(Test-Path "$state/installed.json"){$priorVersion=(Read-JsonFile "$state/installed.json").version}
        $initial=Get-FileState $GameDirectory @($version.files.name)
        New-Item -ItemType Directory -Path $saved | Out-Null
        foreach($row in $initial){
            if($row.sha256 -notin $version.files.sha256){
                Copy-Item -LiteralPath "$GameDirectory/$($row.name)" -Destination $saved
                Assert-Hash "$saved/$($row.name)" $row.sha256
                $catalog["$saved/$($row.name)"]=$row
            }
        }
        foreach($row in (Get-FileState $output @($version.files.name|Where-Object {$_ -notlike 'font_*'}))){
            $catalog["$output/$($row.name)"]=$row
        }
        foreach($dir in $arialDir,$notoDir){
            foreach($row in (Get-FileState $dir @($version.files.name|Where-Object {$_ -match '^(font|config)_'}))){
                $catalog["$dir/$($row.name)"]=$row
            }
        }
        $labels=@('','Диалоги, меню и Arial','Диалоги и Arial','Диалоги и Noto Sans','Системные сообщения и Noto Sans','Системные сообщения и штатный шрифт','Только диалоги и штатный шрифт')
        $changedGame=$true
        $passed=@{}
        foreach($index in 1..6){
            $passed[$index]=Invoke-Step "$index" $labels[$index]
        }
        $graphicsOK=Invoke-Step '7' 'Русские диалоги и графика, штатный шрифт'
        $same=@($version.files | Where-Object { $_.name -like 'config_*' -and $_.sha256 -eq $catalog["$output/$($_.name)"].sha256 })
        Add-ReportLine "Контрольная пересборка config: совпадают с оригиналом $($same.Count) из 2 файлов по SHA-256."
        $controlOK=Invoke-Step '8' 'Пересборка без перевода'
        $passed[7]=$graphicsOK
        Write-Event "TEST9 использует результаты TEST5 (все сообщения) и TEST8 (контрольная пересборка)."
        Find-MessageIssue $controlOK $passed[5]
        $best=7,1,2,3,6 | Where-Object {$passed[$_]} | Select-Object -First 1
        if($best){
            Set-Variant "$best"
            $summary="Оставлен TEST$best. Для русского текста используйте английский языковой слот."
        }else{
            Set-Variant 'previous'
            Assert-FileState $GameDirectory $initial
            $summary='Варианты с русскими диалогами не прошли. Возвращены файлы, которые были до проверки.'
        }
        $finished=$true
    }catch{
        $failure=$_
        $cancelled=$failure.Exception -is [OperationCanceledException]
        Write-Event "Остановка проверки: $($failure.Exception.GetType().Name)"
        if($changedGame -and !$finished){
            try {
                Assert-GameClosed
                Set-Variant 'previous'
                Assert-FileState $GameDirectory $initial
                Write-Event 'Прежние файлы восстановлены.'
            } catch {
                Write-Event 'Возврат прежнего состояния не завершён. Закройте игру и нажмите «Вернуть оригиналы».'
                throw
            }
        }
        if(!$cancelled){throw $failure}
        $summary='Проверка отменена. Возвращены прежние файлы.'
    }finally{
        Add-ReportLine ('СВОДКА   |   '+($session.Answers -join '   |   '))
    }
    Write-Event "Итог: $summary"
    Show-Result $summary
}
