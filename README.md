# Русификация The Quintessential Quintuplets: Memories of a Quintessential Summer

Здесь находятся только скрипты и JSON-патчи перевода. Файлов игры, её архивов, резервных копий и сторонних утилит в репозитории нет.

Неофициальный некоммерческий патч для лицензионной Steam-копии. Права на игру и оригинальный текст принадлежат правообладателям. По вопросам нарушения прав можно создать issue или связаться с владельцем репозитория. Спорные материалы будут рассмотрены и при необходимости удалены.

## Прогресс перевода

Сценарные тексты переведены: диалоги, имена персонажей и варианты ответа. Полная вычитка и проверка отображения в игре ещё не закончены. Графический интерфейс пока остаётся английским.

Проверены 538 сценарных JSON, в том числе 533 файла сцен. Исправлены пропущенные подписи, тексты перед выбором и ошибка в первой реплике вступления. Результаты проверки: [TRANSLATION_AUDIT.md](TRANSLATION_AUDIT.md).

**Изменённые диалоговые поля: 100%** `[████████████████████]`

**19 489 / 19 489** полей реплик с английским текстом в оригинале изменены. Это проверка покрытия перевода; она не заменяет вычитку. Интерфейс и надписи на изображениях в этот подсчёт не входят.

В патчах подготовлены:

- Диалоги вступления `op_01`-`op_05` и основных глав `ca01`-`ca07` (164 файла), а также каталоги вариантов выбора. Проверены поля английского языкового слота в вариантах и связанных записях `scenelist`: английских остатков не найдено.
- Дополнительные диалоги `cl01`-`cl05` (20 файлов), сцены готовки `co01`-`co05` (15 файлов) и реакции на блюда `ea01`-`ea30` (90 файлов).
- Утренние сцены `gu01`-`gu05` (15 файлов), вечерние сцены `ni01`-`ni05` (15 файлов) и общие сцены `se_01`-`se_07` (7 файлов).
- Все 27 сюжетных файлов дополнительных событий `st01`-`st05`, включая связанные варианты выбора; служебный `standlist` диалогов не содержит.
- Все 150 сцен `up` (`up01`-`up05`): занятия и дополнительные события со всеми пятью сёстрами.
- Сцена `go_01`, концовки `ed01`-`ed07` (14 файлов), обучение `tu01_01` и `tu02_01` с вариантами выбора.
- Каталог из 116 системных строк и дополнительный перевод названия видеоматериала `MOVIE_TEXT14`. Отдельные графические меню пока остаются английскими.

Остальные текстовые ресурсы, графика и интерфейс требуют дополнительной проверки и перевода. Отображение исправленных блоков в игре и полная литературная вычитка ещё не выполнены.

## Что установить

1. Лицензионную Steam-версию игры.
2. [Git для Windows](https://git-scm.com/download/win).
3. [FreeMote Toolkit - официальные релизы](https://github.com/UlyssesWu/FreeMote/releases). Распакуйте его, например, в `D:\translate\tools\FreeMote`.

## Новый компьютер: подготовка

```powershell
git clone https://github.com/Lavoris-Sec/translate-ru-quintessential-quintuplets-memories-summer.git D:\translate\goto-ru
New-Item -ItemType Directory -Force D:\translate\goto-ru\work\goto01 | Out-Null
```

Закройте игру. Папка игры обычно находится здесь:

```text
<SteamLibrary>\steamapps\common\goto01\windata
```

Создайте резервную копию сценария, заменив `W:` на свой диск Steam:

```powershell
$game = 'W:\SteamLibrary\steamapps\common\goto01\windata'
$backup = 'D:\translate\goto-ru\backup\goto01-scenario-original'
New-Item -ItemType Directory -Force $backup | Out-Null
Copy-Item "$game\scenario_info.psb.m", "$game\scenario_body.bin" -Destination $backup
```

## Возврат английского оригинала

Закройте игру и восстановите два исходных файла из резервной копии:

```powershell
$game = 'W:\SteamLibrary\steamapps\common\goto01\windata'
$backup = 'D:\translate\goto-ru\backup\goto01-scenario-original'
Copy-Item "$backup\scenario_info.psb.m", "$backup\scenario_body.bin" -Destination $game -Force
```

Если резервной копии уже нет, в Steam откройте свойства игры → «Установленные файлы» → «Проверить целостность файлов». Steam заново загрузит оригинальные архивы.

## Распаковка

```powershell
$tool = 'D:\translate\tools\FreeMote\PsbDecompile.exe'
$game = 'W:\SteamLibrary\steamapps\common\goto01\windata'
$work = 'D:\translate\goto-ru\work\goto01\scenario'
& $tool info-psb -k 523aad2de7132 -l 131 "$game\scenario_info.psb.m" -o $work -a
```

Сценарии появятся в `$work\scenario`.

## Применение переводов

После распаковки скрипт применяет патчи из манифеста, автоматически находит патчи основных глав `goto01-caNN_NN-*.json` и применяет каталоги. Дополнительные сценарные патчи и каталоги необходимо включать в `translation/goto01-apply-manifest.json`.

```powershell
$repo = 'D:\translate\goto-ru'
& "$repo\scripts\Apply-AllTranslations.ps1"
```

Используйте автоскрипт: он различает диалоговые патчи (`scene/text`) и каталоги (`file/jsonPath`) и сохраняет порядок применения из манифеста. Каталоги нельзя передавать напрямую в `Apply-DialogueBlock.ps1`.

## Сборка и установка

FreeMote записывает результат в текущую папку PowerShell, поэтому собирать нужно не в папке игры:

```powershell
$builder = 'D:\translate\tools\FreeMote\PsBuild.exe'
$build = 'D:\translate\goto-ru\work\build'
New-Item -ItemType Directory -Force $build | Out-Null
Set-Location $build
& $builder info-psb 'D:\translate\goto-ru\work\goto01\scenario\scenario_info.psb.m.json'
```

Дождитесь строки `Done.`, затем при закрытой игре:

```powershell
Copy-Item "$build\scenario_info.psb.m" -Destination "$game\scenario_info.psb.m" -Force
Copy-Item "$build\scenario_body.bin" -Destination "$game\scenario_body.bin" -Force
```

## Важно

- Steam-проверка целостности вернёт оригинальные архивы.
- Файлы игры в репозиторий не загружаются.
- Скрипт применяет текстовые патчи к распакованным сценариям и конфигурации; шрифт и архив конфигурации требуют отдельной подготовки и сборки. Подписи отдельных графических меню, включая экран настроек, пока могут оставаться английскими.
- Проверка интерфейса 1 ноября 2026: подписи настроек находятся в графическом атласе `motion/option.psb.m/text_en-texture.png`, ресурсы титульного экрана - в `motion/title.psb.m/text_en#000-texture.png` и `text_en#001-texture.png`. Это требует отдельной работы с графикой и проверки в игре; перевод этих ресурсов пока не выполнен.
