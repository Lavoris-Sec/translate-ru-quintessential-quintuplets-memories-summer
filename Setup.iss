[Setup]
AppId=QQ-Memories-RU
AppName=Русификатор QQ Memories
AppVersion={#PatchVersion}
AppPublisher=Lavoris-Sec
DefaultDirName={localappdata}\QQ-RusPatch\launcher
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#ReleaseDir}
OutputBaseFilename=QQ-Memories-RU-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
Uninstallable=no
CloseApplications=no
SetupLogging=yes
InfoBeforeFile={#PayloadDir}\installer\Before.txt
InfoAfterFile={#PayloadDir}\installer\Checklist.txt

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Files]
Source: "{#PayloadDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\QQ Memories - Русификатор\Восстановить оригинал"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoLogo -NoProfile -ExecutionPolicy Bypass -File ""{app}\Bootstrap.ps1"" -Packaged -Graphical -Mode Restore"; WorkingDir: "{app}"
Name: "{userprograms}\QQ Memories - Русификатор\Что проверить в игре"; Filename: "{app}\installer\Checklist.txt"; WorkingDir: "{app}"

[Code]
procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
  Launcher, Parameters, LogDirectory: String;
begin
  if CurStep <> ssPostInstall then
    Exit;
  Launcher := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
  Parameters := '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' +
    ExpandConstant('{app}\Bootstrap.ps1') + '" -Packaged -Graphical';
  LogDirectory := ExpandConstant('{localappdata}\QQ-RusPatch\logs');
  WizardForm.StatusLabel.Caption := 'Выбор папки, загрузка, сборка и проверка архивов';
  WizardForm.FilenameLabel.Caption := 'Ход работы показан в окне PowerShell. Журналы: ' + LogDirectory;
  if not Exec(Launcher, Parameters, ExpandConstant('{app}'), SW_SHOWNORMAL, ewWaitUntilTerminated, ResultCode) then
    RaiseException('Не удалось запустить Windows PowerShell. Код: ' + IntToStr(ResultCode));
  if ResultCode = 2 then
    RaiseException('Установка патча отменена.');
  if ResultCode <> 0 then
    RaiseException('Установка патча остановлена. Журналы: ' + LogDirectory);
end;
