function Add-ReportLine([string]$Text){
    [IO.File]::AppendAllText($report,$Text+[Environment]::NewLine,[Text.UTF8Encoding]::new($true))
}
function Initialize-Metrics {
    if ('QQMetrics' -as [type]) {return}
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class QQMetrics {
    [StructLayout(LayoutKind.Sequential)] struct Mem {
        public uint length,load;
        public ulong total,free,page,avail,virtualSize,virtualFree,extended;
    }
    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx(ref Mem mem);
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle,out long kernel,out long user);
    [DllImport("kernel32.dll")] public static extern uint GetACP();
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,ExactSpelling=true)] static extern int GetSystemDefaultLocaleName(StringBuilder name,int len);
    public static string Locale() {
        var b=new StringBuilder(85);
        return GetSystemDefaultLocaleName(b,85)>0?b.ToString():"?";
    }
    public static long[] Read(){
        Mem m=new Mem(); m.length=(uint)Marshal.SizeOf(typeof(Mem));
        long i,k,u;
        if(!GlobalMemoryStatusEx(ref m)||!GetSystemTimes(out i,out k,out u))throw new InvalidOperationException();
        return new long[]{k+u,i,(long)m.total,(long)m.free};
    }
}
"@
}
function Write-SystemDetails {
    Add-ReportLine 'QQ MEMORIES   |   TEST AUTO 1-9   |   Steam 2507610'
    Add-ReportLine ("Начало: "+(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
    Add-ReportLine '-------------------------------------------------------------'
    try {
        $os=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        Add-ReportLine "Windows $($os.DisplayVersion), сборка $($os.CurrentBuild).$($os.UBR). Логических процессоров: $([Environment]::ProcessorCount)"
        Add-ReportLine "Формат пользователя: $((Get-Culture).Name) | Язык интерфейса: $((Get-UICulture).Name)"
        Initialize-Metrics
        $m=[QQMetrics]::Read()
        Add-ReportLine "Системная локаль: $([QQMetrics]::Locale()) | Кодовая страница ANSI: $([QQMetrics]::GetACP())"
        Add-ReportLine ("ОЗУ: {0:N0} МБ, доступно {1:N0} МБ" -f ($m[2]/1MB),($m[3]/1MB))
    } catch { Add-ReportLine 'Часть сведений о системе недоступна.' }
    try {
        $cards=@(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue | Where-Object PSChildName -Match '^\d{4}$' | Get-ItemProperty -Name DriverDesc,DriverVersion -ErrorAction SilentlyContinue)
        if(!$cards.Count){throw 'driver'}
        foreach($card in $cards){Add-ReportLine "Видеодрайвер Windows: $($card.DriverDesc) | $($card.DriverVersion)"}
    } catch {Add-ReportLine 'Версия видеодрайвера недоступна.'}
    Add-ReportLine 'ЦП в % от всей системы за интервал. ОЗУ в МБ. Прочерк означает отсутствие замера.'
    Add-ReportLine 'ОЗУ игры = рабочий набор. Частная = выделенная частная память процесса.'
    Add-ReportLine 'События Windows за время запуска могут быть сопутствующими.'
}
function Write-MetricRow($Process,$Sample){
    $elapsed=$Sample.Clock.Elapsed.TotalSeconds
    $cpu='-';$load='-';$free='-';$ram='-';$privateBytes='-';$status='нет процесса'
    try {
        $m=[QQMetrics]::Read()
        $free=[math]::Round($m[3]/1MB)
        if($Sample.System){
            $dt=$m[0]-$Sample.System[0]
            if($dt -gt 0){$load=[math]::Round(100*(1-($m[1]-$Sample.System[1])/$dt),1)}
        }
        $Sample.System=$m
    } catch {}
    if($Process){
        try {
            $Process.Refresh()
            if($Process.HasExited){
                $status='завершён, код 0x{0:X8}' -f $Process.ExitCode
            } else {
                $ram=[math]::Round($Process.WorkingSet64/1MB)
                $privateBytes=[math]::Round($Process.PrivateMemorySize64/1MB)
                $used=$Process.TotalProcessorTime.TotalSeconds
                $interval=$elapsed-$Sample.Time
                if($null -ne $Sample.Used -and $interval -gt 0.1){
                    $cpu=[math]::Round(100*($used-$Sample.Used)/$interval/[Environment]::ProcessorCount,2)
                }
                $Sample.Used=$used
                $status=if($Process.MainWindowHandle -eq 0){'нет окна'}else{'окно есть'}
            }
        } catch {$status='процесс недоступен'}
    }
    $Sample.Time=$elapsed
    Add-ReportLine ('{0,6:N1} | {1,8} | {2,8} | {3,8} | {4,8} | {5,9} | {6}' -f $elapsed,$cpu,$load,$ram,$privateBytes,$free,$status)
}
function Write-GameHeader {
    Add-ReportLine '  Сек. | ЦП игры  | ЦП всего | ОЗУ игры | Частная  | Доступно  | Окно игры'
}
function Write-GameSamples($Process){
    $s=@{Clock=[Diagnostics.Stopwatch]::StartNew()}
    Write-GameHeader
    foreach($second in 0,3,6,9,12,15){
        $delay=1000*$second-$s.Clock.ElapsedMilliseconds
        if($delay -gt 0){Start-Sleep -Milliseconds $delay}
        Write-MetricRow $Process $s
    }
    return $s
}
function Format-RelatedEvent($Event){
    $provider=$Event.ProviderName
    $id=$Event.Id
    $prefix="$($Event.TimeCreated.ToString('HH:mm:ss')) | $provider $id"
    if($provider -eq 'nvlddmkm' -and $id -in 13,14,153){return "$prefix | Событие драйвера NVIDIA"}
    if($provider -eq 'Display' -and $id -eq 4101){return "$prefix | Перезапуск видеодрайвера"}
    if($provider -eq 'Microsoft-Windows-Resource-Exhaustion-Detector' -and $id -eq 2004){return "$prefix | Нехватка виртуальной памяти"}
    if($provider -notin 'Application Error','Application Hang','Windows Error Reporting','.NET Runtime'){return}
    $xml=[xml]$Event.ToXml()
    $fields=@{}
    $isGame=$false
    foreach($node in $xml.Event.EventData.ChildNodes){
        $value=$node.InnerText
        if($value -match '(?i)(?<![\w.-])5toubun_steam\.exe(?![\w.-])'){$isGame=$true}
        if($node -is [Xml.XmlElement]){$fields[$node.GetAttribute('Name')]=$value}
    }
    if(!$isGame){return}
    $line="$prefix | 5toubun_steam.exe"
    foreach($field in 'EventName','ModuleName','ExceptionCode','FaultingOffset','HangType','P4','P7'){
        $value=$fields[$field]
        if($value -and $value -match '^[a-zA-Z0-9._+-]{1,70}$'){
            if($field -eq 'P4' -and $value -notmatch '\.(dll|exe)$'){continue}
            if($field -eq 'P7' -and $value -notmatch '^[0-9a-f]{8}$'){continue}
            $line+=" | $field=$value"
        }
    }
    return $line
}
function Write-GameEvents([datetime]$Since){
    $until=Get-Date
    Add-ReportLine "События Windows ($($Since.ToString('HH:mm:ss')) - $($until.ToString('HH:mm:ss')))"
    foreach($logName in 'Application','System'){
        $ids=if($logName -eq 'Application'){1000,1001,1002,1026}else{4101,2004,13,14,153}
        try {
            $records=@(Get-WinEvent -FilterHashtable @{LogName=$logName;Id=$ids;StartTime=$Since;EndTime=$until} -ErrorAction Stop)
            $related=@(foreach($record in $records){Format-RelatedEvent $record})
            if(!$related.Count){Add-ReportLine "  $logName | подходящих записей нет"}
            else {foreach($line in $related){Add-ReportLine "  $line"}}
        }catch{
            if($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*'){Add-ReportLine "  $logName | подходящих записей нет"}
            else {Add-ReportLine "  $logName | журнал недоступен или ошибка чтения"}
        }
    }
}
