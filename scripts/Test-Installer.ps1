param([string]$TestRoot=(Join-Path $env:TEMP ('QQ-tests-'+[guid]::NewGuid().ToString('N'))))
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Installer.Common.ps1')
. (Join-Path $PSScriptRoot 'Dependency.Tools.ps1')
$results=[System.Collections.Generic.List[string]]::new()
function Expect-Failure([scriptblock]$Action,[string]$Pattern) {
    $caught=$false
    try { & $Action } catch { if ($_.Exception.Message -notmatch $Pattern) { throw };$caught=$true }
    if (-not $caught) { throw "Ожидалась ошибка: $Pattern" }
}
$game=Join-Path $TestRoot 'Игра с пробелами';$new=Join-Path $TestRoot 'Новая сборка';$state=Join-Path $TestRoot 'Состояние'
New-Item -ItemType Directory -Force -Path $game,$new,$state | Out-Null
foreach ($name in 'a.bin','b.bin') { [IO.File]::WriteAllText((Join-Path $game $name),'original '+$name);[IO.File]::WriteAllText((Join-Path $new $name),'translated '+$name) }
$original=Get-FileState $game @('a.bin','b.bin');$updated=Get-FileState $new @('a.bin','b.bin');$version=@{files=$original}
Expect-Failure { Assert-Hash (Join-Path $game 'a.bin') ('0'*64) } 'SHA-256'
$results.Add('Неверный хеш отклонён')
Expect-Failure { Assert-FreeSpace $TestRoot ([long]::MaxValue) } 'Недостаточно места'
$results.Add('Недостаток места отклонён')
$clean=Get-VerifiedOriginals $game $state $version
Assert-FileState $clean $original
Install-FileSet $new $game $state $updated 'test'
Assert-FileState $game $updated
Assert-KnownGame $game $version $state
$again=Get-VerifiedOriginals $game $state $version
if ($again -ne $clean) { throw 'Изменился путь чистых оригиналов.' }
Assert-FileState $clean $original
$results.Add('Установка по пути с кириллицей; оригиналы сохранены один раз')
Install-FileSet $new $game $state $updated 'test-repeat'
Assert-FileState $game $updated
Install-FileSet $clean $game $state $original 'original'
Assert-FileState $game $original
$results.Add('Повторная установка и откат')
[IO.File]::WriteAllText((Join-Path $game 'a.bin'),'unknown')
Expect-Failure { Assert-KnownGame $game $version $state } 'Неизвестная версия'
Copy-Item -LiteralPath (Join-Path $clean 'a.bin') -Destination (Join-Path $game 'a.bin') -Force
$results.Add('Неизвестная версия остановлена')
$realCheck=(Get-Item Function:Assert-GameClosed).ScriptBlock
$script:checks=0
function Assert-GameClosed { $script:checks++;if ($script:checks -eq 4) { throw 'Внедрённый сбой после первой замены' } }
try { Expect-Failure { Install-FileSet $new $game $state $updated 'failure' } 'Внедрённый сбой' }
finally { Set-Item Function:Assert-GameClosed $realCheck }
Assert-FileState $game $original
$results.Add('Ошибка после первой замены возвращает прежний набор')
$backup=Join-Path $TestRoot 'Прерванная операция';New-Item -ItemType Directory -Path $backup | Out-Null
foreach ($r in $original) { Copy-Item -LiteralPath (Join-Path $clean $r.name) -Destination (Join-Path $backup $r.name) }
Copy-Item -LiteralPath (Join-Path $new 'a.bin') -Destination (Join-Path $game 'a.bin') -Force
$previous=Read-JsonFile (Join-Path $state 'installed.json')
Save-JsonFile @{gameDirectory=$game;backup=$backup;before=$original;previousInstalled=$previous} (Join-Path $state 'transaction.json')
Restore-PendingTransaction $state $game
Assert-FileState $game $original
$results.Add('Восстановление по журналу после прерывания')
$dep=@{version='test';url='https://example.invalid/tool.zip';sha256=('0'*64);executable='tool.exe'}
function Invoke-WebRequest { param($Uri,$OutFile,$TimeoutSec,[switch]$UseBasicParsing) throw 'Сеть недоступна' }
Expect-Failure { Get-PortableDependency $dep 'offline' $TestRoot } 'Сеть недоступна'
function Invoke-WebRequest { param($Uri,$OutFile,$TimeoutSec,[switch]$UseBasicParsing) [IO.File]::WriteAllText($OutFile,'damaged download') }
Expect-Failure { Get-PortableDependency $dep 'damaged' $TestRoot } 'SHA-256'
$script:attempts=0
$payload='complete download'
$fixture=Join-Path $TestRoot 'fixture'
[IO.File]::WriteAllText($fixture,$payload)
$dep.sha256=Get-Sha $fixture
function Invoke-WebRequest {
    param($Uri,$OutFile,$TimeoutSec,[switch]$UseBasicParsing)
    $script:attempts++
    if (Test-Path -LiteralPath $OutFile) { throw 'Partial download was reused' }
    if ($script:attempts -eq 1) { [IO.File]::WriteAllText($OutFile,'partial'); throw 'Connection interrupted' }
    [IO.File]::WriteAllText($OutFile,$payload)
}
# The test payload isn't ZIP. Reaching the ZIP reader proves the retry passed SHA-256.
Expect-Failure { Get-PortableDependency $dep 'retry' $TestRoot } 'Central Directory|центральн|архив'
if ($script:attempts -ne 2) { throw 'Ожидалось две попытки загрузки.' }
Assert-Hash (Join-Path $TestRoot 'downloads/retry-test.zip') $dep.sha256
$results.Add('Оборванная загрузка повторяется с нуля')
Remove-Item Function:Invoke-WebRequest
if (Test-Path -LiteralPath (Join-Path $TestRoot 'downloads/damaged-test.zip')) { throw 'Повреждённая загрузка попала в кэш.' }
Assert-FileState $game $original
$results.Add('Нет сети и повреждённая загрузка: игра не меняется')
Save-JsonFile @{passed=$results.ToArray();scope='Изолированные проверки функций на тестовых файлах; не заменяют полную установку игры.'} (Join-Path $TestRoot 'results.json')
$results | ForEach-Object { Write-Host "Пройдено: $_" }
