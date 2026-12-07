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
function InitializeSetup(): Boolean;
var
  SetupPath, HashPath, Expected, Digest, Contents: String;
  Raw: AnsiString;
  I: Integer;
begin
  Result := False;
  SetupPath := ExpandConstant('{srcexe}');
  HashPath := SetupPath + '.sha256';
  if not LoadStringFromFile(HashPath, Raw) then
  begin
    SuppressibleMsgBox('Не удалось прочитать файл SHA-256:' + #13#10 + HashPath + #13#10 +
      'Скачайте EXE и файл .sha256 из одного релиза GitHub и положите их рядом.', mbError, MB_OK, IDOK);
    Exit;
  end;
  Contents := Trim(String(Raw));
  Expected := Uppercase(Copy(Contents, 1, 64));
  if (Length(Expected) = 64) and (Pos(#13, Contents) = 0) and (Pos(#10, Contents) = 0) then
  begin
    Result := True;
    for I := 1 to 64 do
      if Pos(Expected[I], '0123456789ABCDEF') = 0 then
        Result := False;
    if Result and (Length(Contents) > 64) then
    begin
      Result := (Contents[65] = ' ') or (Contents[65] = #9);
    end;
  end;
  if not Result then
  begin
    SuppressibleMsgBox('Файл .sha256 имеет неверный формат. Скачайте его заново из релиза GitHub.', mbError, MB_OK, IDOK);
    Exit;
  end;
  Result := False;
  try
    Digest := Uppercase(GetSHA256OfFile(SetupPath));
  except
    SuppressibleMsgBox('Не удалось вычислить SHA-256 установщика. Скачайте EXE заново.', mbError, MB_OK, IDOK);
    Exit;
  end;
  if Digest <> Expected then
  begin
    SuppressibleMsgBox('SHA-256 установщика не совпадает. Скачайте оба файла заново из одного релиза GitHub.', mbError, MB_OK, IDOK);
    Exit;
  end;
  Log('Installer SHA-256 matched the adjacent checksum file.');
  Result := True;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
  Launcher, Parameters: String;
begin
  if CurStep <> ssPostInstall then
    Exit;
  Launcher := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
  Parameters := '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' +
    ExpandConstant('{app}\Bootstrap.ps1') + '" -Packaged -Graphical';
  WizardForm.StatusLabel.Caption := 'Выбор папки, загрузка, сборка и проверка архивов';
  WizardForm.FilenameLabel.Caption := 'Ход работы показан в окне PowerShell. Журналы сохраняются в выбранной рабочей папке.';
  if not Exec(Launcher, Parameters, ExpandConstant('{app}'), SW_SHOWNORMAL, ewWaitUntilTerminated, ResultCode) then
    RaiseException('Не удалось запустить Windows PowerShell. Код: ' + IntToStr(ResultCode));
  if ResultCode = 2 then
  begin
    RaiseException('Установка патча отменена. Файлы игры не изменены.');
  end;
  if ResultCode <> 0 then
    RaiseException('Установка патча остановлена. Причина была показана в окне установщика.');
end;
