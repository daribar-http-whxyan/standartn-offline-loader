#define MyAppName "Utochka"
#define MyAppVersion "2.1.0"
#define MyAppExeName "utochka.exe"
#define MyAppDir "C:\Open-Sources\Utochka-D"

[Setup]
AppName={#MyAppName}
AppVersion={#MyAppVersion}
DefaultDirName={#MyAppDir}
DisableDirPage=yes
PrivilegesRequired=admin
OutputBaseFilename=utochka-setup-win7
Compression=lzma2
SolidCompression=yes
DisableProgramGroupPage=yes
Uninstallable=no
SetupLogging=yes

[Dirs]
Name: "{app}"; Permissions: everyone-full

[Files]
Source: "curl.exe"; DestDir: "{tmp}"; Flags: dontcopy
Source: "cacert.pem"; DestDir: "{tmp}"; Flags: dontcopy

[Registry]
Root: HKLM; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; \
  ValueType: string; ValueName: "Utochka"; ValueData: """{app}\{#MyAppExeName}"""; \
  Flags: uninsdeletevalue

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Launch Utochka"; \
  Flags: nowait postinstall skipifsilent

[Code]
const
  API_BASE = 'https://prod-backoffice.daribar.com/api/internal/offline-applier/updater';
  APP_VERSION = '{#MyAppVersion}';
  VC_REDIST_URL = 'https://aka.ms/vs/17/release/vc_redist.x86.exe';

var
  TokenPage: TInputQueryWizardPage;
  ProgressPage: TOutputProgressWizardPage;
  ExpectedSHA256: string;
  CurlExtracted: Boolean;
  LastCurlError: string;

procedure EnsureCurl;
begin
  if not CurlExtracted then
  begin
    ExtractTemporaryFile('curl.exe');
    ExtractTemporaryFile('cacert.pem');
    CurlExtracted := True;
    Log('curl.exe extracted to: ' + ExpandConstant('{tmp}\curl.exe'));
    Log('cacert.pem extracted to: ' + ExpandConstant('{tmp}\cacert.pem'));
  end;
end;

function CurlPath: string;
begin
  Result := ExpandConstant('{tmp}\curl.exe');
end;

function CaCertPath: string;
begin
  Result := ExpandConstant('{tmp}\cacert.pem');
end;

function ReadFileAsString(const FileName: string): string;
var
  Lines: TArrayOfString;
  I: Integer;
begin
  Result := '';
  if LoadStringsFromFile(FileName, Lines) then
  begin
    for I := 0 to GetArrayLength(Lines) - 1 do
    begin
      if I > 0 then
        Result := Result + #13#10;
      Result := Result + Lines[I];
    end;
  end;
end;

function CurlExec(const Args: string; var ExitCode: Integer): Boolean;
var
  StderrFile, Cmd: string;
  Ok: Boolean;
begin
  StderrFile := ExpandConstant('{tmp}\curl_stderr.txt');
  LastCurlError := '';
  Cmd := '/c ""' + CurlPath + '" --connect-timeout 30 --max-time 300 ' + Args + ' 2>"' + StderrFile + '""';
  Log('CurlExec cmd: ' + Cmd);
  Ok := Exec(ExpandConstant('{cmd}'), Cmd, '', SW_HIDE, ewWaitUntilTerminated, ExitCode);
  if not Ok then
  begin
    LastCurlError := 'Failed to launch curl.exe (Exec returned False)';
    Log('CurlExec: ' + LastCurlError);
    Result := False;
    Exit;
  end;
  Log('CurlExec exit code: ' + IntToStr(ExitCode));
  if ExitCode <> 0 then
  begin
    LastCurlError := ReadFileAsString(StderrFile);
    if LastCurlError = '' then
      LastCurlError := 'curl exit code ' + IntToStr(ExitCode);
    Log('CurlExec error: ' + LastCurlError);
  end;
  DeleteFile(StderrFile);
  Result := True;
end;

function HttpPost(const Url, Body: string; var ResponseCode: Integer): string;
var
  OutFile, BodyFile: string;
  Code, P: Integer;
  BodyLines: TArrayOfString;
begin
  Result := '';
  ResponseCode := 0;
  EnsureCurl;
  OutFile := ExpandConstant('{tmp}\curl_response.txt');
  BodyFile := ExpandConstant('{tmp}\curl_body.json');

  SetArrayLength(BodyLines, 1);
  BodyLines[0] := Body;
  SaveStringsToFile(BodyFile, BodyLines, False);

  Log('HttpPost URL: ' + Url);
  P := Pos('"token":"', Body);
  if P > 0 then
    Log('HttpPost Body: ' + Copy(Body, 1, P + 8) + '***"}}')
  else
    Log('HttpPost Body: ' + Body);
  if CurlExec('--cacert "' + CaCertPath + '" -s -f -X POST -H "Content-Type: application/json"' + ' -d @"' + BodyFile + '" -o "' + OutFile + '" "' + Url + '"', Code) then
  begin
    if Code = 0 then
    begin
      ResponseCode := 200;
      Result := ReadFileAsString(OutFile);
      Log('HttpPost response: ' + Result);
    end else
      ResponseCode := Code;
  end;
  DeleteFile(OutFile);
  DeleteFile(BodyFile);
end;

function HttpDownloadFile(const Url, DestPath: string): Boolean;
var
  Code: Integer;
begin
  Result := False;
  EnsureCurl;
  Log('HttpDownloadFile: ' + Url + ' -> ' + DestPath);
  if CurlExec('--cacert "' + CaCertPath + '" -f -L -o "' + DestPath + '" "' + Url + '"', Code) then
    Result := (Code = 0);
end;

function HttpPostDownloadFile(const Url, Body, DestPath: string): Boolean;
var
  Code: Integer;
  BodyFile: string;
  BodyLines: TArrayOfString;
begin
  Result := False;
  EnsureCurl;
  BodyFile := ExpandConstant('{tmp}\curl_body.json');
  SetArrayLength(BodyLines, 1);
  BodyLines[0] := Body;
  SaveStringsToFile(BodyFile, BodyLines, False);

  Log('HttpPostDownloadFile: ' + Url + ' -> ' + DestPath);
  if CurlExec('--cacert "' + CaCertPath + '" -f -X POST -H "Content-Type: application/json"' + ' -d @"' + BodyFile + '" -o "' + DestPath + '" "' + Url + '"', Code) then
    Result := (Code = 0);
  DeleteFile(BodyFile);
end;

function JsonGetValue(const Json, Key: string): string;
var
  P, Q: Integer;
  SearchKey: string;
begin
  Result := '';
  SearchKey := '"' + Key + '"';
  P := Pos(SearchKey, Json);
  if P = 0 then Exit;
  P := P + Length(SearchKey);
  while (P <= Length(Json)) and ((Json[P] = ' ') or (Json[P] = ':') or (Json[P] = #9)) do
    P := P + 1;
  if (P > Length(Json)) or (Json[P] <> '"') then Exit;
  P := P + 1;
  Q := P;
  while (Q <= Length(Json)) and (Json[Q] <> '"') do
    Q := Q + 1;
  Result := Copy(Json, P, Q - P);
end;

procedure CleanupOldVersions;
var
  ResultCode: Integer;
begin
  Log('Step 0/7: Cleaning up old versions...');
  Exec(ExpandConstant('{cmd}'), '/c schtasks /Delete /TN "UtochkaGuard" /F', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Log('schtasks /Delete UtochkaGuard exit code: ' + IntToStr(ResultCode));
  Exec(ExpandConstant('{cmd}'), '/c taskkill /f /im standartn-offline.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec(ExpandConstant('{cmd}'), '/c taskkill /f /im utochka.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec(ExpandConstant('{cmd}'), '/c taskkill /f /im daritest.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);

  DelTree('C:\Daribar\standartn-offline', True, True, True);
  DelTree(ExpandConstant('{pf}\Utochka'), True, True, True);
  if IsWin64 then
    DelTree(ExpandConstant('{commonpf64}\Utochka'), True, True, True);

  RegDeleteValue(HKEY_CURRENT_USER, 'Software\Microsoft\Windows\CurrentVersion\Run', 'StandartnOffline');
  RegDeleteValue(HKEY_CURRENT_USER, 'Software\Microsoft\Windows\CurrentVersion\Run', 'daritest');
  RegDeleteValue(HKEY_CURRENT_USER, 'Software\Microsoft\Windows\CurrentVersion\Run', 'DariTest');
end;

function ValidateToken(const Token: string): Boolean;
var
  Url, Body, Response: string;
  ResponseCode: Integer;
begin
  Result := False;
  Url := API_BASE + '/version?env=prod';
  Body := '{"version":"' + APP_VERSION + '","data":{"token":"' + Token + '"}}';
  Response := HttpPost(Url, Body, ResponseCode);
  if ResponseCode = 200 then
  begin
    ExpectedSHA256 := JsonGetValue(Response, 'sha256');
    Result := (ExpectedSHA256 <> '');
    if not Result then
      Log('ValidateToken: sha256 not found in response');
  end else
    Log('ValidateToken failed: ResponseCode=' + IntToStr(ResponseCode));
end;

function DownloadVCRedist(const DestPath: string): Boolean;
begin
  Log('DownloadVCRedist: arch=' + VC_REDIST_URL);
  Result := HttpDownloadFile(VC_REDIST_URL, DestPath);
end;

procedure InstallVCRedist(const FilePath: string);
var
  ResultCode: Integer;
begin
  Exec(FilePath, '/install /quiet /norestart', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Log('DownloadVCRedist: installer exit code ' + IntToStr(ResultCode));
  DeleteFile(FilePath);
end;

function DownloadUtochka(const Token, DestPath: string): Boolean;
var
  Url, Body: string;
begin
  Url := API_BASE + '/download?env=prod';
  Body := '{"version":"' + APP_VERSION + '","data":{"token":"' + Token + '"}}';
  Result := HttpPostDownloadFile(Url, Body, DestPath);
end;

function VerifySHA256(const FilePath, Expected: string): Boolean;
var
  TmpFile: string;
  Lines: TArrayOfString;
  ActualHash: string;
  ResultCode: Integer;
begin
  Result := False;
  TmpFile := ExpandConstant('{tmp}\sha256_out.txt');
  if Exec(ExpandConstant('{cmd}'), '/c certutil -hashfile "' + FilePath + '" SHA256 > "' + TmpFile + '"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode) then
  begin
    if (ResultCode = 0) and LoadStringsFromFile(TmpFile, Lines) then
    begin
      if GetArrayLength(Lines) >= 2 then
      begin
        ActualHash := Trim(Lines[1]);
        StringChangeEx(ActualHash, ' ', '', True);
        Result := (CompareText(ActualHash, Expected) = 0);
        if not Result then
          Log('SHA256 mismatch: expected=' + Expected + ', actual=' + ActualHash);
      end;
    end;
  end;
  DeleteFile(TmpFile);
end;

function FileHashMatches(const FileName, Expected: string): Boolean;
begin
  try
    Result := (CompareText(GetSHA256OfFile(FileName), Expected) = 0);
  except
    Log('Hash check failed for ' + FileName + ': ' + GetExceptionMessage);
    Result := False;
  end;
end;

function MoveAside(const FileName: string): Boolean;
var
  I: Integer;
begin
  Result := True;
  if not FileExists(FileName) then
    Exit;
  if DeleteFile(FileName) then
    Exit;
  for I := 1 to 9 do
  begin
    if (not FileExists(FileName + '.' + IntToStr(I))) and RenameFile(FileName, FileName + '.' + IntToStr(I)) then
    begin
      Log('Moved stale ' + FileName + ' to ' + FileName + '.' + IntToStr(I));
      Exit;
    end;
  end;
  Log('Cannot remove stale ' + FileName);
  Result := False;
end;

function StageUtochka(const SourceExe, StagedExe, AppExe, BackupExe: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to 9 do
  begin
    DeleteFile(BackupExe + '.' + IntToStr(I));
    DeleteFile(StagedExe + '.' + IntToStr(I));
  end;
  if (not FileExists(AppExe)) and FileExists(BackupExe) then
  begin
    if not RenameFile(BackupExe, AppExe) then
    begin
      Log('Cannot restore previous utochka.exe from ' + BackupExe);
      Exit;
    end;
    Log('Previous utochka.exe restored from ' + BackupExe);
  end;
  if not MoveAside(BackupExe) then
    Exit;
  if not MoveAside(StagedExe) then
    Exit;
  if not CopyFile(SourceExe, StagedExe, False) then
  begin
    Log('Cannot copy new utochka.exe to ' + StagedExe);
    Exit;
  end;
  if not FileHashMatches(StagedExe, ExpectedSHA256) then
  begin
    Log('Staged utochka.exe hash mismatch: ' + StagedExe);
    DeleteFile(StagedExe);
    Exit;
  end;
  Log('New utochka.exe staged: ' + StagedExe);
  Result := True;
end;

function UtochkaState: Integer;
var
  ListFile: string;
  ResultCode: Integer;
begin
  Result := -1;
  ListFile := ExpandConstant('{tmp}\tasklist.txt');
  if Exec(ExpandConstant('{cmd}'), '/c tasklist /FI "IMAGENAME eq utochka.exe" /NH > "' + ListFile + '"', '', SW_HIDE, ewWaitUntilTerminated, ResultCode) then
  begin
    if ResultCode = 0 then
    begin
      if Pos('utochka.exe', Lowercase(ReadFileAsString(ListFile))) > 0 then
        Result := 1
      else
        Result := 0;
    end else
      Log('tasklist failed, exit code ' + IntToStr(ResultCode));
  end else
    Log('tasklist could not be started');
  DeleteFile(ListFile);
end;

function StopUtochka: Boolean;
var
  I, State, ResultCode: Integer;
begin
  Result := False;
  for I := 1 to 15 do
  begin
    State := UtochkaState;
    if State = 0 then
    begin
      Result := True;
      Exit;
    end;
    Exec(ExpandConstant('{cmd}'), '/c taskkill /f /im utochka.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    Log('taskkill utochka.exe exit code ' + IntToStr(ResultCode) + ', attempt ' + IntToStr(I));
    Sleep(1000);
    if State < 0 then
    begin
      Log('Process list is unavailable, continuing after taskkill');
      Sleep(2000);
      Result := True;
      Exit;
    end;
  end;
  Result := (UtochkaState <> 1);
end;

function SwapUtochka(const StagedExe, AppExe, BackupExe: string): Boolean;
var
  Moved: Boolean;
  I, ResultCode: Integer;
begin
  Result := False;
  Moved := False;
  for I := 1 to 10 do
  begin
    if not FileExists(StagedExe) then
    begin
      Log('Staged utochka.exe is missing: ' + StagedExe);
      Break;
    end;
    if not Moved then
      Moved := (not FileExists(AppExe)) or RenameFile(AppExe, BackupExe);
    if Moved and RenameFile(StagedExe, AppExe) then
    begin
      Log('utochka.exe replaced: ' + AppExe);
      Result := True;
      Exit;
    end;
    Log('Replacing utochka.exe failed, attempt ' + IntToStr(I));
    Exec(ExpandConstant('{cmd}'), '/c taskkill /f /im utochka.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    Sleep(2000);
  end;
  if Moved and FileExists(BackupExe) and (not FileExists(AppExe)) then
  begin
    for I := 1 to 10 do
    begin
      if RenameFile(BackupExe, AppExe) then
      begin
        Log('Previous utochka.exe restored');
        Exit;
      end;
      Sleep(1000);
    end;
    Log('Restoring previous utochka.exe failed');
  end;
end;

procedure CreateConfig(const Token: string);
var
  ConfigPath: string;
  Lines: TArrayOfString;
begin
  ConfigPath := ExpandConstant('{app}\config.toml');
  if FileExists(ConfigPath) then
  begin
    Log('config.toml already exists, skipping');
    Exit;
  end;
  SetArrayLength(Lines, 6);
  Lines[0] := '[app]';
  Lines[1] := '    env = "prod"';
  Lines[2] := '';
  Lines[3] := '[pharmacy]';
  Lines[4] := '    token = "' + Token + '"';
  Lines[5] := '    pharmacy_code = ""';
  SaveStringsToFile(ConfigPath, Lines, False);
end;

procedure InitializeWizard;
begin
  CurlExtracted := False;
  TokenPage := CreateInputQueryPage(wpWelcome,
    'Authentication', 'Enter your pharmacy token',
    'Please enter the token provided by Daribar:');
  TokenPage.Add('Token:', False);
  ProgressPage := CreateOutputProgressPage('Installing Utochka', 'Please wait while Setup downloads and installs Utochka.');
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Token: string;
begin
  Result := True;
  if CurPageID = TokenPage.ID then
  begin
    Token := Trim(TokenPage.Values[0]);
    if Token = '' then
    begin
      MsgBox('Token is required.', mbError, MB_OK);
      Result := False;
      Exit;
    end;
    WizardForm.StatusLabel.Caption := '[1/7] Checking token...';
    if not ValidateToken(Token) then
    begin
      MsgBox('Invalid token or server unavailable.' + #13#10#13#10 + 'Details: ' + LastCurlError, mbError, MB_OK);
      Result := False;
    end;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Token, NewExe, AppExe, StagedExe, BackupExe, VCFile: string;
  VCReady, HadOld: Boolean;
  ResultCode: Integer;
begin
  Result := '';
  Token := Trim(TokenPage.Values[0]);
  NewExe := ExpandConstant('{tmp}\utochka-new.exe');
  AppExe := ExpandConstant('{app}\{#MyAppExeName}');
  StagedExe := AppExe + '.new';
  BackupExe := AppExe + '.old';
  VCFile := ExpandConstant('{tmp}\vc_redist.x86.exe');
  ProgressPage.Show;
  try
    ProgressPage.ProgressBar.Visible := True;
    ProgressPage.ProgressBar.Style := npbstMarquee;
    ProgressPage.SetText('[2/7] Downloading VC++ Runtime...', '');
    VCReady := DownloadVCRedist(VCFile);

    ProgressPage.SetText('[3/7] Downloading utochka.exe...', '');
    if not DownloadUtochka(Token, NewExe) then
    begin
      Result := 'Failed to download utochka.exe.' + #13#10#13#10 + 'Details: ' + LastCurlError;
      Log('PrepareToInstall: ' + Result);
      Exit;
    end;

    ProgressPage.SetText('[4/7] Verifying SHA256...', '');
    if not VerifySHA256(NewExe, ExpectedSHA256) then
    begin
      DeleteFile(NewExe);
      Result := 'SHA256 verification failed! The downloaded file is corrupted.';
      Log('PrepareToInstall: ' + Result);
      Exit;
    end;

    ForceDirectories(ExpandConstant('{app}'));
    Log('App directory: ' + ExpandConstant('{app}'));
    if not StageUtochka(NewExe, StagedExe, AppExe, BackupExe) then
    begin
      Result := 'Failed to prepare utochka.exe in ' + ExpandConstant('{app}') + '. Nothing was changed.';
      Log('PrepareToInstall: ' + Result);
      Exit;
    end;
    DeleteFile(NewExe);

    ProgressPage.SetText('[5/7] Stopping old version...', '');
    HadOld := FileExists(AppExe);
    CleanupOldVersions;
    if not StopUtochka then
    begin
      DeleteFile(StagedExe);
      Result := 'Could not stop the running Utochka. Please close it or restart the computer, then run Setup again.';
      Log('PrepareToInstall: ' + Result);
      Exit;
    end;

    ProgressPage.SetText('[6/7] Installing VC++ Runtime...', '');
    if VCReady then
      InstallVCRedist(VCFile)
    else
      Log('Warning: failed to install VC++ Runtime, continuing...');

    ProgressPage.SetText('[7/7] Replacing utochka.exe...', '');
    if not StopUtochka then
    begin
      DeleteFile(StagedExe);
      Result := 'Could not stop the running Utochka. Please close it or restart the computer, then run Setup again.';
      Log('PrepareToInstall: ' + Result);
      Exit;
    end;
    if not SwapUtochka(StagedExe, AppExe, BackupExe) then
    begin
      if HadOld and FileExists(AppExe) then
      begin
        if ExecAsOriginalUser(AppExe, '', ExpandConstant('{app}'), SW_SHOWNORMAL, ewNoWait, ResultCode) then
          Result := 'Failed to replace utochka.exe. The previous version was started again.'
        else
          Result := 'Failed to replace utochka.exe. Please start Utochka manually.';
      end else if HadOld and FileExists(BackupExe) then
        Result := 'Failed to replace utochka.exe. The previous version is saved as ' + BackupExe + '.'
      else
        Result := 'Failed to install utochka.exe.';
      Log('PrepareToInstall: ' + Result);
      Exit;
    end;
    if FileExists(BackupExe) and (not DeleteFile(BackupExe)) then
      Log('Previous utochka.exe kept as ' + BackupExe);
  finally
    ProgressPage.Hide;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Token: string;
begin
  if CurStep = ssInstall then
  begin
    Token := Trim(TokenPage.Values[0]);
    WizardForm.StatusLabel.Caption := 'Creating config.toml...';
    CreateConfig(Token);
  end;
end;
