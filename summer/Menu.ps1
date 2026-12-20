param([ValidateSet('ui','check','check-beta','check-stable')][string]$Mode='ui')
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
[Windows.Forms.Application]::EnableVisualStyles()
. "$PSScriptRoot/scripts/Installer.Common.ps1"
$feed='https://raw.githubusercontent.com/Lavoris-Sec/translate-ru-quintessential-quintuplets-memories-summer/distribution'
$homeDir=Join-Path $env:LOCALAPPDATA 'QQ-RusPatch'
$spec=Read-JsonFile "$PSScriptRoot/game-version.json"
$client=[Net.Http.HttpClient]::new()
$client.Timeout=[TimeSpan]::FromSeconds(120)
$client.MaxResponseContentBufferSize=64MB
$client.DefaultRequestHeaders.UserAgent.ParseAdd('QQ-Summer/1.1')
function Read-Release($path){
    & "$PSScriptRoot/Verify.ps1" $path
    $info=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((Read-JsonFile $path).payload))|ConvertFrom-Json
    if($info.game -ne 2507610 -or $info.build -ne 13840879 -or $info.format -ne 1 -or $info.version -notmatch '^\d+\.\d+\.\d+$' -or $info.sha256 -notmatch '^[a-f0-9]{64}$'){throw 'Нужна новая версия установщика.'}
    return $info
}
function Expand-Release($info){
    $file="$PSScriptRoot/data.zip"
    if($info.sha256 -ne $embedded.sha256 -or $Mode -like 'check-*'){
        $file="$PSScriptRoot/$($info.sha256).zip"
        if(!(Test-Path -LiteralPath $file)){
            $job=$client.GetByteArrayAsync("$feed/$($info.sha256).zip")
            while(!$job.IsCompleted){[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 70}
            [IO.File]::WriteAllBytes($file,$job.GetAwaiter().GetResult())
        }
    }
    Assert-Hash $file $info.sha256
    $zip=[IO.Compression.ZipFile]::OpenRead($file)
    try{
        $seen=@{}
        foreach($e in $zip.Entries){
            $n=$e.FullName
            if($n -cnotmatch '^(translation/((scenes|system)/[a-z0-9_]+|graphics-manifest|ending-credit|goto01-apply-manifest)\.json|assets/(graphics/[a-f0-9]{24}|ending-credit)\.png)\z' -or $seen[$n] -or $e.Length -ne $e.CompressedLength){throw "Неподдерживаемый файл $n"}
            $seen[$n]=1
        }
        foreach($e in $zip.Entries){
            $to=Join-Path $PSScriptRoot $e.FullName
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e,$to,$true)
        }
    }finally{$zip.Dispose()}
    Save-JsonFile @{version=$info.version} "$PSScriptRoot/version.json"
}
function Get-SavedPath($g){
    $key=Split-Path (Get-GameStateDirectory $homeDir $g) -Leaf
    Join-Path $homeDir "workspace-$key.json"
}
function Find-Work($g){
    if(!$g){return ''}
    $saved=Get-SavedPath $g
    $drives=@([IO.DriveInfo]::GetDrives()|Where-Object {$_.IsReady -and $_.DriveType -eq 'Fixed'}|Sort-Object AvailableFreeSpace -Descending)
    $options=@()
    if(Test-Path -LiteralPath $saved){try{$options+=@( (Read-JsonFile $saved).path )}catch{}}
    $options+=$homeDir
    foreach($d in $drives){$options+=Join-Path $d.RootDirectory.FullName 'QQ-RusPatch'}
    foreach($dir in $options){
        if(!$dir){continue}
        try{if(Test-Path -LiteralPath (Join-Path (Get-GameStateDirectory $dir $g) 'original')){return $dir}}catch{}
    }
    foreach($d in $drives){
        if($d.AvailableFreeSpace -lt 27GB){continue}
        $dir=Join-Path $d.RootDirectory.FullName 'QQ-RusPatch'
        if($d.Name -eq [IO.Path]::GetPathRoot($homeDir)){$dir=$homeDir}
        try{Assert-InstallSpace $dir $g (($spec.files|Measure-Object size -Maximum).Maximum);return $dir}catch{}
    }
    return $homeDir
}
function Get-Installed{
    if(!$game.Text -or !$work.Text){return ''}
    $file=Join-Path (Get-GameStateDirectory $work.Text $game.Text) 'installed.json'
    if(Test-Path -LiteralPath $file){return (Read-JsonFile $file).version}
    return ''
}
function Update-Labels{
    $v=Get-Installed
    $status.Text="$channelName $($selected.version)    |    "+$(if(!$game.Text){'Укажите папку игры'}elseif(!$v){'Установка не найдена'}elseif($v -eq 'original'){'Оригинал Steam'}else{"Установлено $v"})
    $install.Text=if(!$v -or $v -eq 'original'){'Установить перевод'}elseif($v -eq $selected.version){'Проверить файлы'}else{'Обновить перевод'}
}
function Set-Busy($on){
    $script:busy=$on
    foreach($c in $buttons){$c.Enabled=!$on}
    $progress.Visible=$on
}
function Search-Release{
    Set-Busy $true
    $status.Text='Проверяем обновления на GitHub...'
    $script:selected=$embedded
    $script:channelName='Встроенная версия'
    $channel=if($beta.Checked){'beta'}else{'stable'}
    try{
        $timeout=[Threading.CancellationTokenSource]::new(10000)
        $job=$client.GetByteArrayAsync("$feed/$channel.json",$timeout.Token)
        while(!$job.IsCompleted){[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 60}
        $bytes=$job.GetAwaiter().GetResult()
        if($bytes.Length -gt 65536){throw 'Неверный размер ответа'}
        [IO.File]::WriteAllBytes("$PSScriptRoot/channel.json",$bytes)
        $script:selected=Read-Release "$PSScriptRoot/channel.json"
        $script:channelName=$channel.ToUpperInvariant()
        $message.Text='Подпись проверена. Игра должна быть закрыта.'
    }catch{
        $message.Text="Канал недоступен. Доступна встроенная версия. $($_.Exception.Message)"
        if($Mode -like 'check-*'){$script:feedFailure=$_.Exception.Message}
    }finally{if($timeout){$timeout.Dispose()};Set-Busy $false}
    Update-Labels
}
function Invoke-Action($action){
    $lock=$null
    try{
        $g=Resolve-PatchGameDirectory $game.Text
        Assert-GameFiles $g $spec
        Assert-GameClosed
        $w=[IO.Path]::GetFullPath($work.Text).TrimEnd('\')
        if($w -notmatch '^[A-Za-z]:\\.' -or ($w+'\').StartsWith(($g+'\'),5) -or ($g+'\').StartsWith(($w+'\'),5)){throw 'Выберите отдельную рабочую папку вне игры.'}
        $state=Get-GameStateDirectory $w $g
        $old=Get-Installed
        $check=$action -eq 'Install' -and $old -eq $selected.version
        $text=switch($action){
            Test {"Диагностика временно меняет архивы. Игра запустится через Steam до 18 раз. Отвечайте, открылось ли меню. Не загружайте сохранения. Если игра не закроется за 6 секунд, тест завершит её процесс.\n\nВ конце останется лучший рабочий вариант. Отмена через окно теста возвращает прежние файлы. Локальный отчёт содержит ответы, сведения о системе, памяти, видеодрайвере и события Windows. Ничего не отправляется.\n\nНачать Test?"}
            Restore {'Вернуть десять исходных файлов Steam?'}
            Install {if($check){'Проверить десять файлов установленного перевода?'}else{"Установить версию $($selected.version)? Резерв останется в рабочей папке."}}
        }
        if($old -like 'TEST*' -and $action -eq 'Install'){
            $text+=' Сейчас установлен диагностический вариант. Полная установка заменит его, и проблема запуска может вернуться.'
        }
        if($channelName -eq 'Встроенная версия' -and $old -match '^\d+\.\d+\.\d+$' -and [version]$old -gt [version]$selected.version -and $action -ne 'Restore'){throw 'Установленная версия новее встроенной. Проверьте подключение.'}
        if([Windows.Forms.MessageBox]::Show($form,($text.Replace('\n',[Environment]::NewLine)+"\n\n$g\n$w".Replace('\n',[Environment]::NewLine)),'QQ Memories','YesNo','Question','Button2') -ne 'Yes'){return}
        Set-Busy $true
        [void][IO.Directory]::CreateDirectory($homeDir)
        $lock=[IO.File]::Open("$homeDir/launcher.lock",'OpenOrCreate','ReadWrite','None')
        $status.Text='Проверяем файлы...'
        $form.Refresh()
        if($check){
            $records=(Read-JsonFile "$state/installed.json").files
            if($records.Count -ne 10){throw 'Повреждена запись установки'}
            foreach($folder in $g,"$state/original"){
                $list=if($folder -eq $g){$records}else{$spec.files}
                $index=0
                foreach($r in $list){
                    $index++
                    $status.Text=$(if($folder -eq $g){'Игра'}else{'Оригиналы'})+"  •  $index из 10  •  $($r.name)"
                    [Windows.Forms.Application]::DoEvents()
                    Assert-Hash (Join-Path $folder $r.name) $r.sha256
                }
            }
            $message.Text='Все десять файлов и резерв оригиналов проверены.'
            return
        }
        if($action -ne 'Restore'){
            if(!(Test-Path "$env:WINDIR/Fonts/arial.ttf")){throw 'Не найден системный шрифт Arial.'}
            if((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full').Release -lt 528040){throw 'Нужен .NET Framework 4.8.'}
            if($action -eq 'Test' -and !(Test-Path -LiteralPath (Join-Path (Split-Path $g -Parent) '5toubun_steam.exe'))){throw 'Для Test выберите установленную игру Steam.'}
            Assert-InstallSpace $w $g (($spec.files|Measure-Object size -Maximum).Maximum)
            Expand-Release $selected
        }
        Assert-Writable $g
        [void][IO.Directory]::CreateDirectory("$w/logs")
        if($action -ne 'Restore' -and (Test-Path -LiteralPath "$state/original")){
            Save-JsonFile @{path=$w} (Get-SavedPath $g)
        }
        $id=Get-Date -Format 'yyyyMMdd-HHmmss'
        $log="$w/logs/$action-$id.log"
        $worker=@{Install='Install-Russian';Test='Run-Test';Restore='Restore-Original'}[$action]
        $params=@('-NoProfile','-STA','-File',"$PSScriptRoot/scripts/$worker.ps1",'-GameDirectory',$g,'-Workspace',$w,'-Confirmed')
        if($action -ne 'Restore'){$params+=@('-FreeMoteDirectory',"$PSScriptRoot/freemote")}
        $status.Text='Подготовка архивов. Не запускайте игру вручную.'
        $message.Text='Проверяем исходные файлы и резерв. Это может занять несколько минут.'
        $proc=Start-Process -FilePath "$PSHOME/pwsh.exe" -ArgumentList (($params|ForEach-Object {'"'+$_+'"'}) -join ' ') -PassThru -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError "$log.errors"
        while(!$proc.HasExited){
            [Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 200
            $line=Get-Content -LiteralPath $log -Tail 1 -ErrorAction SilentlyContinue
            if($line -like '*Запуск игры через Steam*'){$status.Text='Дождитесь вопроса о запуске. Для переключения окон нажмите Alt+Tab.'}
            if($line){$message.Text=[string]$line}
        }
        $proc.WaitForExit()
        if(Test-Path -LiteralPath "$state/original"){
            Save-JsonFile @{path=$w} (Get-SavedPath $g)
        }
        if($proc.ExitCode -ne 0){
            $reason=Get-Content -LiteralPath $log -Tail 10|Where-Object {$_ -like 'Ошибка:*'}|Select-Object -First 1
            throw "Операция прервана. $reason См. $log и $log.errors"
        }
        $message.Text=@{Install='Готово. Запустите игру на английском языке через Steam.';Test="Диагностика завершена. Отчёт в $w\logs";Restore='Оригиналы восстановлены.'}[$action]
    }catch{[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'QQ Memories','OK','Error')}
    finally{if($lock){$lock.Dispose()};Set-Busy $false;Update-Labels}
}

function Add-ItemControl($kind,$title,$x,$y,$width,$height){
    $c=New-Object "System.Windows.Forms.$kind"
    if($kind -eq 'Button'){
        $c.FlatStyle='Flat'
        $c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(190,205,225)
        $c.FlatAppearance.MouseOverBackColor=[Drawing.Color]::FromArgb(228,240,255)
        $c.BackColor=[Drawing.Color]::FromArgb(245,248,253)
        $c.ForeColor=[Drawing.Color]::FromArgb(27,59,101)
        $c.Cursor='Hand'
    }
    if($kind -eq 'TextBox'){$c.BackColor=[Drawing.Color]::White;$c.TabStop=$false}
    $c.Text=$title
    $c.SetBounds($x,$y,$width,$height)
    $form.Controls.Add($c)
    return $c
}
function Select-Folder($box){
    $picker=[Windows.Forms.FolderBrowserDialog]::new()
    $picker.SelectedPath=$box.Text
    try{
        if($picker.ShowDialog($form) -eq 'OK'){
            if($box -eq $game){
                $dir=Resolve-PatchGameDirectory $picker.SelectedPath
                Assert-GameFiles $dir $spec
                $game.Text=$dir
                $work.Text=Find-Work $dir
            }else{$work.Text=$picker.SelectedPath}
            Update-Labels
        }
    }catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message)}finally{$picker.Dispose()}
}
$embedded=Read-Release "$PSScriptRoot/candidate.json"
$selected=$embedded
$channelName='Встроенная версия'
$form=[Windows.Forms.Form]::new()
$form.Text='QQ Memories • Русский перевод'
$form.StartPosition='CenterScreen'
$form.ClientSize=[Drawing.Size]::new(700,488)
$form.FormBorderStyle='FixedDialog'
$form.MaximizeBox=$false
$form.BackColor='White'
$form.Font=[Drawing.Font]::new('Segoe UI',10)
$title=Add-ItemControl Label 'Memories of a Quintessential Summer' 24 16 660 44
$title.ForeColor=[Drawing.Color]::FromArgb(23,49,86)
$title.Font=[Drawing.Font]::new('Segoe UI',18,[Drawing.FontStyle]::Bold)
$null=Add-ItemControl Label 'Русский перевод   •   Steam   •   Сборка 13840879   •   Lavoris-Sec' 27 64 650 25
$null=Add-ItemControl Label 'Папка игры' 27 103 560 24
$game=Add-ItemControl TextBox '' 27 130 510 30
$choose=Add-ItemControl Button 'Обзор...' 548 127 125 32
$null=Add-ItemControl Label 'Рабочая папка для сборки и резерва оригиналов' 27 172 630 25
$work=Add-ItemControl TextBox '' 27 199 510 30
$change=Add-ItemControl Button 'Изменить' 548 196 125 32
$game.ReadOnly=$work.ReadOnly=$true
$status=Add-ItemControl Label '' 27 247 650 27
$message=Add-ItemControl Label '' 27 278 645 46
$message.ForeColor=[Drawing.Color]::FromArgb(55,75,105)
$beta=Add-ItemControl CheckBox 'Канал Beta' 27 330 155 32
$refresh=Add-ItemControl Button 'Проверить обновления' 227 330 230 34
$notes=Add-ItemControl Button 'Что изменилось?' 468 330 205 34
$progress=Add-ItemControl ProgressBar '' 27 383 646 7
$progress.Style='Marquee'
$progress.Visible=$false
$install=Add-ItemControl Button 'Установить перевод' 27 412 242 48
$install.BackColor=[Drawing.Color]::FromArgb(188,37,52)
$install.ForeColor=[Drawing.Color]::White
$install.FlatStyle='Flat'
$install.FlatAppearance.MouseOverBackColor=[Drawing.Color]::FromArgb(164,26,41)
$install.FlatAppearance.BorderColor=$install.BackColor
$install.FlatAppearance.MouseDownBackColor=[Drawing.Color]::FromArgb(134,20,34)
$test=Add-ItemControl Button 'Test • Диагностика' 280 412 185 48
$restore=Add-ItemControl Button 'Вернуть оригиналы' 476 412 197 48
$buttons=@($choose,$change,$notes,$refresh,$beta,$install,$test,$restore)
$choose.Add_Click({Select-Folder $game})
$change.Add_Click({Select-Folder $work})
$refresh.Add_Click({Search-Release})
$beta.Add_CheckedChanged({Search-Release})
$notes.Add_Click({[void][Windows.Forms.MessageBox]::Show($form,$selected.notes,"Версия $($selected.version)")})
$install.Add_Click({Invoke-Action Install})
$test.Add_Click({Invoke-Action Test})
$restore.Add_Click({Invoke-Action Restore})
$form.Add_FormClosing({if($busy){$_.Cancel=$true}})
$game.Text=Get-GameDirectory -DetectOnly
$work.Text=Find-Work $game.Text
if($Mode -ne 'ui'){
    if($Mode -eq 'check-beta'){$beta.Checked=$true}
    if($Mode -eq 'check-stable'){Search-Release}
    if($Mode -like 'check-*' -and $channelName -eq 'Встроенная версия'){throw "Feed unavailable $feedFailure"}
    Expand-Release $selected
    foreach($n in 'freemote/PsbDecompile.exe','freemote/PsBuild.exe','translation/system/text.json','scripts/Run-Test.ps1','scripts/Install-Russian.ps1'){
        if(!(Test-Path -LiteralPath "$PSScriptRoot/$n")){throw $n}
    }
    foreach($f in Get-ChildItem "$PSScriptRoot/scripts/*.ps1"){
        $errors=$null
        [void][Management.Automation.Language.Parser]::ParseFile($f.FullName,[ref]$null,[ref]$errors)
        if($errors){throw $errors[0]}
    }
    Update-Labels
    [IO.File]::WriteAllLines("$env:TEMP/QQ-Summer-check.txt",@($status.Text,$game.Text,$work.Text))
    exit 0
}
$form.Add_Shown({Search-Release;[void]$install.Focus()})
[void]$form.ShowDialog()
