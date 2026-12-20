$ErrorActionPreference='Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
if((git branch --show-current) -ne 'main'){throw 'Переключитесь на main.'}
if(git status --porcelain -- translation assets summer scripts .github){throw 'Сначала проверьте и зафиксируйте правки перевода и сборщика.'}
if(git diff --cached --name-only){throw 'В индексе есть другие файлы.'}
git fetch origin main
if($LASTEXITCODE){throw 'Не удалось получить main'}
git merge-base --is-ancestor origin/main HEAD
if($LASTEXITCODE){throw 'Сначала синхронизируйте main.'}
git log --oneline origin/main..HEAD
& "$PSScriptRoot/Verify.ps1" "$PSScriptRoot/candidate.json"
$envDoc=Get-Content "$PSScriptRoot/candidate.json" -Raw | ConvertFrom-Json
$v=[version]([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($envDoc.payload))|ConvertFrom-Json).version
$next="$($v.Major).$($v.Minor).$($v.Build+1)"
$notes=Read-Host "Что изменилось в $next для игроков?"
if((Read-Host "Подписать пакет и отправить все указанные коммиты в main для проверки в Beta? Введите ДА") -ne 'ДА'){return}
python -X utf8 summer/release.py sign --version $next --notes $notes
if($LASTEXITCODE){throw 'Подготовка остановлена'}
git add -- summer/candidate.json
if($LASTEXITCODE){throw 'Ошибка индекса'}
git commit -m "Summer $next" -- summer/candidate.json
if($LASTEXITCODE){throw 'Ошибка коммита'}
git push origin main
if($LASTEXITCODE){throw 'Коммит сохранён локально. Проверьте Git и повторите git push origin main.'}
Write-Host 'Проверьте канал Beta. Выпуск Stable выполняется вручную в Actions.'
