function Show-GameDialog([string]$Caption,[string]$Message,[string]$Buttons='OK'){
    Add-Type -AssemblyName System.Windows.Forms
    $owner=[Windows.Forms.Form]::new()
    try {
        $owner.ShowInTaskbar=$true
        $owner.Text=$Caption
        $owner.StartPosition='CenterScreen'
        $owner.Size=[Drawing.Size]::new(1,1)
        $owner.FormBorderStyle='None'
        $owner.Opacity=0.01
        $owner.TopMost=$true
        $owner.Show()
        $owner.Activate()
        $icon=if($Buttons -eq 'OK'){'Information'}else{'Question'}
        return [Windows.Forms.MessageBox]::Show($owner,$Message,$Caption,[Windows.Forms.MessageBoxButtons]$Buttons,[Windows.Forms.MessageBoxIcon]$icon).ToString()
    } finally {$owner.Dispose()}
}
function Show-Result([string]$Message){
    $null=Show-GameDialog 'QQ Memories | Результат проверки' ($Message+[Environment]::NewLine+[Environment]::NewLine+"Отчёт для отправки: $report")
    try {Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"'+$report+'"')} catch {Write-Host "Отчёт: $report"}
}
function Start-GameCheck {
    Assert-GameClosed
    $expected=Join-Path (Split-Path -Parent $GameDirectory) '5toubun_steam.exe'
    if(!(Test-Path -LiteralPath $expected -PathType Leaf)){throw 'В папке игры нет 5toubun_steam.exe.'}
    Write-Event 'Запуск игры через Steam'
    Start-Process -FilePath 'steam://rungameid/2507610'
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $waiting=@{Clock=$watch}
    $nextSample=10
    Write-GameHeader
    Write-MetricRow $null $waiting
    do {
        foreach($candidate in @(Get-Process -Name '5toubun_steam' -ErrorAction SilentlyContinue)){
            if($candidate.HasExited){continue}
            if($candidate.Path -ne $expected){throw 'Steam запустил игру из другой папки. Проверьте путь.'}
            $null=$candidate.Handle
            Write-Event "Игра обнаружена через $($watch.ElapsedMilliseconds) мс, PID $($candidate.Id). Ожидание 15 секунд."
            return $candidate
        }
        if($watch.Elapsed.TotalSeconds -ge $nextSample){
            Write-MetricRow $null $waiting
            $nextSample+=10
        }
        Start-Sleep -Milliseconds 250
    } while($watch.Elapsed.TotalSeconds -lt 120)
    throw 'За 120 секунд игра не появилась. Проверьте вход в Steam и запуск игры через библиотеку.'
}
function Close-TestGame($Game){
    if(!$Game.HasExited){
        $Game.Refresh()
        if(!$Game.HasExited){
            Write-Event 'Закрытие тестового запуска игры'
            try { [void]$Game.CloseMainWindow() } catch {if(!$Game.HasExited){throw}}
            if(!$Game.WaitForExit(6000)){
                if(!$Game.HasExited){
                    Write-Event 'Игра не закрылась за 6 секунд. Завершение только тестового процесса.'
                    try {$Game.Kill()} catch {if(!$Game.HasExited){throw}}
                    if(!$Game.WaitForExit(10000)){throw 'Игра не закрылась. Замена файлов остановлена.'}
                }
            }
        }
    }
    Start-Sleep -Seconds 2
    Assert-GameClosed
    Write-Event 'Игра закрыта'
}
function Invoke-GameCheck([string]$Number,[string]$Title){
    $since=Get-Date
    $gameProcess=$null
    try {
        try {$gameProcess=Start-GameCheck}
        catch {
            $reason=if($_.Exception.Message -like 'За 120 секунд*'){'процесс не появился за 120 секунд'}elseif($_.Exception.Message -like 'Steam запустил*'){'Steam выбрал другую папку'}else{'не удалось запустить игру через Steam'}
            Write-Event "Сбой запуска: $reason"
            throw
        }
        $caption="TEST$Number | $Title"
        $sample=Write-GameSamples $gameProcess
        $nl=[Environment]::NewLine
        if($gameProcess.HasExited){
            Write-Event "Игра завершилась до вопроса. Код $($gameProcess.ExitCode)"
            $question='Игра уже закрылась. Успело ли появиться главное меню?'
        }else{
            $question='Игра загрузилась до главного меню?'
        }
        $hint="Если загрузка ещё идёт, подождите.$nl$nlДа  •  главное меню появилось.$nlНет  •  меню не появилось.$nlОтмена  •  прервать проверку и вернуть прежние файлы.$nl$nlПосле ответа игра закроется автоматически."
        Write-Event 'Запрос результата загрузки'
        $choice=Show-GameDialog $caption ($question+$nl+$nl+$hint) 'YesNoCancel'
        if($sample.Clock.Elapsed.TotalSeconds - $sample.Time -ge 1){Write-MetricRow $gameProcess $sample}
        Write-Event "Кнопка: $choice"
        Close-TestGame $gameProcess
        if($choice -eq 'Yes'){return 'Да'}
        if($choice -eq 'No'){return 'Нет'}
        return 'Отмена'
    } finally {
        if($gameProcess){$gameProcess.Dispose()}
        try {Write-GameEvents $since}catch{Add-ReportLine 'События Windows недоступны.'}
    }
}
