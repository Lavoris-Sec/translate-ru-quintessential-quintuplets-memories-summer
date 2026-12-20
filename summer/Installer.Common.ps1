$ErrorActionPreference = 'Stop'
function Read-JsonFile([string]$Path) { Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json }
function Save-JsonFile($Value, [string]$Path) {
    $json = ConvertTo-Json -InputObject $Value -Depth 100
    [IO.File]::WriteAllText("$Path.tmp", $json, [Text.UTF8Encoding]::new($true))
    if (Test-Path -LiteralPath $Path) { [IO.File]::Replace("$Path.tmp", $Path, [NullString]::Value) }
    else { [IO.File]::Move("$Path.tmp", $Path) }
}
function Get-Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Assert-Hash([string]$Path,[string]$Hash) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -or (Get-Sha $Path) -ne $Hash.ToLowerInvariant()) { throw "Не совпадает SHA-256: $Path" }
}
function Assert-GameClosed {
    if (Get-Process -Name '5toubun_steam','goto01' -ErrorAction SilentlyContinue) { throw 'Закройте игру перед установкой или откатом.' }
}
function Select-PatchDirectory([string]$Title,[string]$Prompt,[string]$InitialPath,[scriptblock]$Validate) {
    Add-Type -AssemblyName System.Windows.Forms
    $form = [Windows.Forms.Form]::new()
    $folder = [Windows.Forms.FolderBrowserDialog]::new()
    try {
        $form.Text = $Title
        $form.StartPosition = 'CenterScreen'
        $form.FormBorderStyle = 'FixedDialog'
        $form.AutoScaleMode = 'Dpi'
        $form.ClientSize = [Drawing.Size]::new(610,126)
        $form.MaximizeBox = $false
        $form.MinimizeBox = $false
        $label = [Windows.Forms.Label]::new()
        $label.Text = $Prompt
        $label.SetBounds(12,12,580,35)
        $path = [Windows.Forms.TextBox]::new()
        $path.Text = $InitialPath
        $path.SetBounds(12,52,481,26)
        $browse = [Windows.Forms.Button]::new()
        $browse.Text = 'Обзор…'
        $browse.SetBounds(502,50,96,26)
        $folder.Description = $Title
        $folder.ShowNewFolderButton = $false
        $browse.Add_Click({
            $current = $path.Text.Trim().Trim('"')
            if ([IO.Directory]::Exists($current)) { $folder.SelectedPath = $current }
            if ($folder.ShowDialog($form) -eq 'OK') { $path.Text = $folder.SelectedPath }
        })
        $ok = [Windows.Forms.Button]::new()
        $ok.Text = 'Продолжить'
        $ok.DialogResult = 'OK'
        $ok.SetBounds(394,88,99,27)
        $cancel = [Windows.Forms.Button]::new()
        $cancel.Text = 'Отмена'
        $cancel.DialogResult = 'Cancel'
        $cancel.SetBounds(502,88,96,27)
        $form.Controls.AddRange(@($label,$path,$browse,$ok,$cancel))
        $form.AcceptButton = $ok
        $form.CancelButton = $cancel
        while ($true) {
            $form.ActiveControl = $path
            $path.SelectAll()
            if ($form.ShowDialog() -ne 'OK') { throw [OperationCanceledException]::new('Выбор папки отменён.') }
            try { return & $Validate ($path.Text.Trim().Trim('"')) }
            catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,$Title,'OK','Warning') }
            $form.DialogResult = 'None'
        }
    } finally { $folder.Dispose(); $form.Dispose() }
}
function Resolve-PatchGameDirectory([string]$Given) {
    if (-not $Given -or -not (Test-Path -LiteralPath $Given -PathType Container)) {
        throw 'Укажите существующую папку игры или её подпапку windata.'
    }
    $path = (Resolve-Path -LiteralPath $Given).Path
    $data = Join-Path $path 'windata'
    if (Test-Path -LiteralPath $data -PathType Container) { return $data }
    return $path
}
function Assert-GameFiles([string]$Directory,$Version) {
    foreach ($file in $Version.files) {
        if (-not (Test-Path -LiteralPath (Join-Path $Directory $file.name) -PathType Leaf)) {
            throw "В папке $Directory отсутствует файл $($file.name). Откройте Steam → Свойства игры → Установленные файлы → Обзор и выберите открытую папку игры или её подпапку windata."
        }
    }
}
function Get-GameDirectory {
    param([string]$Given,[switch]$OfferChange,$Version,[switch]$DetectOnly)
    if ($Given) { return Resolve-PatchGameDirectory $Given }
    $libraries = [System.Collections.Generic.List[string]]::new()
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $libraries.Add($steam)
        $vdf = Join-Path $steam 'steamapps/libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($m in [regex]::Matches([IO.File]::ReadAllText($vdf), '"path"\s*"([^"]+)"')) { $libraries.Add($m.Groups[1].Value.Replace('\\','\')) }
        }
    }
    $found = @()
    foreach ($library in $libraries | Select-Object -Unique) {
        $acf = Join-Path $library 'steamapps/appmanifest_2507610.acf'
        if (Test-Path -LiteralPath $acf) {
            $match = [regex]::Match([IO.File]::ReadAllText($acf),'"installdir"\s*"([^"]+)"')
            if ($match.Success) {
                $candidate = Join-Path $library "steamapps/common/$($match.Groups[1].Value)/windata"
                if (Test-Path -LiteralPath (Join-Path $candidate 'scenario_info.psb.m')) { $found += $candidate }
            }
        }
    }
    $detected = ''
    if ($found.Count -eq 1) {
        $detected = (Resolve-Path -LiteralPath $found[0]).Path
        if (-not $OfferChange) { return $detected }
    }
    if($DetectOnly){return ""}
    return Select-PatchDirectory 'Папка игры' 'Вставьте путь к папке Steam-игры или её подпапке windata. Если Steam нашёл игру, её путь уже указан.' $detected {
        param($entry)
        $directory = Resolve-PatchGameDirectory $entry
        if ($Version) { Assert-GameFiles $directory $Version }
        return $directory
    }
}
function Get-GameStateDirectory([string]$Workspace,[string]$GameDirectory) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($GameDirectory).TrimEnd('\').ToLowerInvariant()))).Replace('-','').Substring(0,20) }
    finally { $sha.Dispose() }
    Join-Path $Workspace "games/$key"
}
function Assert-FreeSpace([string]$Path,[long]$Required) {
    $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path))
    $drive = [IO.DriveInfo]::new($root)
    if ($drive.AvailableFreeSpace -lt $Required) { throw ('Недостаточно места на {0}: нужно {1:N1} ГБ, свободно {2:N1} ГБ.' -f $root,($Required/1e9),($drive.AvailableFreeSpace/1e9)) }
}
function Assert-InstallSpace([string]$Workspace,[string]$GameDirectory,[long]$LargestFile) {
    # One expanded image archive at a time, plus packed files, backup and tools.
    # The expanded trees are removed before the transactional file replacement.
    $workspaceDrive = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Workspace))
    $gameDrive = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($GameDirectory))
    $stageSize = $LargestFile + 16MB
    $required = 27GB
    Assert-FreeSpace $Workspace $required
    if ($workspaceDrive -ne $gameDrive) { Assert-FreeSpace $GameDirectory $stageSize }
}
function Assert-ReplacementSpace([string]$Workspace,[string]$GameDirectory,[long]$RollbackBytes,[long]$LargestFile) {
    $workspaceDrive = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Workspace))
    $gameDrive = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($GameDirectory))
    $rollbackSize = $RollbackBytes + 64MB
    $stageSize = $LargestFile + 16MB
    if ($workspaceDrive -eq $gameDrive) { Assert-FreeSpace $Workspace ($rollbackSize + $stageSize) }
    else {
        Assert-FreeSpace $Workspace $rollbackSize
        Assert-FreeSpace $GameDirectory $stageSize
    }
}
function Assert-Writable([string]$Directory) {
    $probe = Join-Path $Directory ('.qq-write-'+[guid]::NewGuid().ToString('N'))
    try { [IO.File]::WriteAllText($probe,''); [IO.File]::Delete($probe) }
    catch [UnauthorizedAccessException] { throw 'Нет прав записи в папку игры. Запустите CMD от имени администратора только для этой установки.' }
}
function Get-FileState([string]$Directory,$Names) {
    $result = @()
    foreach ($name in $Names) {
        $path = Join-Path $Directory $name
        $result += [pscustomobject]@{name=$name;sha256=(Get-Sha $path);size=(Get-Item -LiteralPath $path).Length}
    }
    return ,$result
}
function Assert-FileState([string]$Directory,$Records) {
    foreach ($r in $Records) { Assert-Hash (Join-Path $Directory $r.name) $r.sha256 }
}
function Assert-KnownGame([string]$GameDirectory,$Version,[string]$StateDirectory) {
    $installedPath = Join-Path $StateDirectory 'installed.json'
    $installed = if (Test-Path -LiteralPath $installedPath) { Read-JsonFile $installedPath } else { $null }
    foreach ($original in $Version.files) {
        $actual = Get-Sha (Join-Path $GameDirectory $original.name)
        $allowed = @($original.sha256)
        if ($installed) { $allowed += @($installed.files | Where-Object name -eq $original.name | ForEach-Object sha256) }
        if ($actual -notin $allowed) { throw "Неизвестная версия файла $($original.name). Нужна поддерживаемая чистая версия Steam или ранее установленный этим установщиком патч. Файлы игры не изменены." }
    }
}
function Get-VerifiedOriginals([string]$GameDirectory,[string]$StateDirectory,$Version) {
    $original = Join-Path $StateDirectory 'original'
    if (Test-Path -LiteralPath $original) { Assert-FileState $original $Version.files; return $original }
    Assert-FileState $GameDirectory $Version.files
    $stage = Join-Path $StateDirectory ('original-'+[guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    foreach ($r in $Version.files) { Copy-Item -LiteralPath (Join-Path $GameDirectory $r.name) -Destination (Join-Path $stage $r.name) }
    Assert-FileState $stage $Version.files
    Move-Item -LiteralPath $stage -Destination $original
    return $original
}
function Restore-PendingTransaction([string]$StateDirectory,[string]$GameDirectory) {
    $journalPath = Join-Path $StateDirectory 'transaction.json'
    if (-not (Test-Path -LiteralPath $journalPath)) { return }
    Assert-GameClosed
    $journal = Read-JsonFile $journalPath
    if ($journal.gameDirectory -ne $GameDirectory) { throw 'Путь игры в журнале восстановления не совпадает.' }
    Assert-FileState $journal.backup $journal.before
    Write-Host 'Восстановление файлов после незавершённой операции...'
    foreach ($r in $journal.before) {
        $target = Join-Path $GameDirectory $r.name
        if ((Get-Sha $target) -eq $r.sha256) { continue }
        $temp = "$target.qq-new"
        Copy-Item -LiteralPath (Join-Path $journal.backup $r.name) -Destination $temp -Force
        Assert-Hash $temp $r.sha256
        [IO.File]::Replace($temp,$target,[NullString]::Value)
    }
    Assert-FileState $GameDirectory $journal.before
    # installed.json was changed only after the new files passed verification.
    if ($journal.previousInstalled) { Save-JsonFile $journal.previousInstalled (Join-Path $StateDirectory 'installed.json') }
    elseif (Test-Path -LiteralPath (Join-Path $StateDirectory 'installed.json')) { Remove-Item -LiteralPath (Join-Path $StateDirectory 'installed.json') }
    Remove-Item -LiteralPath $journalPath
}
function Install-FileSet([string]$From,[string]$GameDirectory,[string]$StateDirectory,$Records,[string]$VersionLabel,$FullSet=$Records) {
    Assert-GameClosed
    Assert-FileState $From $Records
    Assert-Writable $GameDirectory
    $before = Get-FileState $GameDirectory @($Records.name)
    $backup = Join-Path $StateDirectory ('rollback-'+[guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $backup | Out-Null
    foreach ($r in $before) { Copy-Item -LiteralPath (Join-Path $GameDirectory $r.name) -Destination (Join-Path $backup $r.name) }
    Assert-FileState $backup $before
    $installedPath = Join-Path $StateDirectory 'installed.json'
    $previous = if (Test-Path -LiteralPath $installedPath) { Read-JsonFile $installedPath } else { $null }
    $journal = @{gameDirectory=$GameDirectory;backup=$backup;before=$before;previousInstalled=$previous}
    Save-JsonFile $journal (Join-Path $StateDirectory 'transaction.json')
    try {
        # Stage one file at a time; each replacement is atomic on the game's volume.
        foreach ($r in $Records | Sort-Object size -Descending) {
            Assert-GameClosed
            $target = Join-Path $GameDirectory $r.name
            $prior = @($before | Where-Object name -eq $r.name)[0]
            Assert-Hash $target $prior.sha256
            if ($prior.sha256 -eq $r.sha256) { continue }
            $temp = "$target.qq-new"
            Copy-Item -LiteralPath (Join-Path $From $r.name) -Destination $temp -Force
            Assert-Hash $temp $r.sha256
            Assert-GameClosed
            [IO.File]::Replace($temp,$target,[NullString]::Value)
        }
        Assert-FileState $GameDirectory $FullSet
        Save-JsonFile @{version=$VersionLabel;files=$FullSet;gameDirectory=$GameDirectory} $installedPath
        Remove-Item -LiteralPath (Join-Path $StateDirectory 'transaction.json')
    } catch {
        $failure = $_
        Restore-PendingTransaction $StateDirectory $GameDirectory
        throw $failure
    } finally {
        foreach ($r in $Records) {
            $temp = Join-Path $GameDirectory ($r.name+'.qq-new')
            if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp }
        }
    }
    # Keep one verified clean original forever; a successful transaction no longer needs its duplicate.
    foreach ($r in $before) { Remove-Item -LiteralPath (Join-Path $backup $r.name) }
    Remove-Item -LiteralPath $backup
}
