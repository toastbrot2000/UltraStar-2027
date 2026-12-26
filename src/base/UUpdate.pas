// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UUpdate;

{*
 * New versions from the releases on GitHub. Only for a game that was put there
 * by the installer: it writes update.ini next to the program, with the name of
 * the repository. At the start the game asks GitHub quietly, at most once a
 * day. Nothing is loaded before the player says yes in the main menu. Then the
 * installer of the new version is loaded and compared with the SHA-256 that
 * GitHub names, the game ends, and the installer starts it again.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  UWebClient;

type
  TRelease = record
    Version: string; // without the "v"
    Url: string;     // of the installer
    Sha256: string;  // lower case
  end;

  TUpdateState = (usNone, usFound, usLoading, usReady, usFailed);

  TUpdate = class
    private
      fRepo: string;
      fRelease: TRelease;
      fState: TUpdateState;
      fThread: TThread;
      fFile: string;
      procedure Check;
    public
      constructor Create;
      destructor Destroy; override; // starts the installer if it is ready
      procedure Tick;
      procedure Apply; // the setting was changed
      procedure Load;
      function Possible: boolean;
      function Loaded: integer; // percent of the download
      function Line: UTF8String; // for the main menu, '' = nothing
      property State: TUpdateState read fState;
      property Release: TRelease read fRelease;
  end;

var
  Update: TUpdate;

function NewerVersion(const A, B: string): boolean; // 1.10 is newer than 1.9
function ReadRelease(const Json: RawByteString; const Home: string; out R: TRelease): boolean;
// for the tests: one question as the update check asks it, and the digest of a download
function UpdateGet(const Url: string; Dest: TStream; Limit: int64; Progress: TWebProgress): boolean;
function Sha256Of(M: TMemoryStream): string;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  ShellApi,
  {$ENDIF}
  fpjson,
  jsonparser,
  IniFiles,
  SysUtils,
  UConfig,
  UIni,
  ULanguage,
  ULog,
  UPath,
  UPlatform;

const
  cSource = 'UUpdate';
  MAX_JSON = 4 * 1024 * 1024;
  MAX_SETUP = 500 * 1024 * 1024;

// ---------------------------------------------------------------- rules

function NewerVersion(const A, B: string): boolean;

  function Part(const S: string; Index: integer): integer;
  var
    P: TStringArray;
  begin
    P := S.Split(['.']);
    Result := 0;
    if Index <= High(P) then
      Result := StrToIntDef(P[Index], 0);
  end;

var
  I: integer;
begin
  for I := 0 to 3 do
    if Part(A, I) <> Part(B, I) then
      Exit(Part(A, I) > Part(B, I));
  Result := false;
end;

function ReadRelease(const Json: RawByteString; const Home: string; out R: TRelease): boolean;
var
  Data: TJSONData;
  List: TJSONArray;
  A: TJSONObject;
  I: integer;
  Name, Digest: string;
  C: char;
begin
  Result := false;
  R := Default(TRelease);
  Data := nil;
  try
    try
      Data := GetJSON(Json);
      if not (Data is TJSONObject) then
        Exit;
      R.Version := TJSONObject(Data).Get('tag_name', '');
      if (R.Version <> '') and (R.Version[1] in ['v', 'V']) then
        Delete(R.Version, 1, 1);
      if R.Version = '' then
        Exit;
      for C in R.Version do // it is shown and compared
        if not (C in ['0'..'9', '.']) then
          Exit;
      List := TJSONObject(Data).Get('assets', TJSONArray(nil));
      if List = nil then
        Exit;
      for I := 0 to List.Count - 1 do
      begin
        if not (List[I] is TJSONObject) then
          Continue;
        A := TJSONObject(List[I]);
        Name := LowerCase(A.Get('name', ''));
        if (Pos('setup', Name) = 0) or (ExtractFileExt(Name) <> '.exe') then
          Continue;
        Digest := LowerCase(A.Get('digest', ''));
        R.Url := A.Get('browser_download_url', '');
        // without a checksum, or from somewhere else, it is not used
        if (Copy(Digest, 1, 7) = 'sha256:') and (Length(Digest) = 71) and (Pos(LowerCase(Home), LowerCase(R.Url)) = 1) then
        begin
          R.Sha256 := Copy(Digest, 8, 64);
          Exit(true);
        end;
      end;
    except
      on E: Exception do
        Result := false;
    end;
  finally
    Data.Free;
  end;
end;

// ---------------------------------------------------------------- network

type
  TUpdateThread = class(TThread)
    private
      fUrl, fHome: string;
      fTarget: string;     // '' = only ask for the newest release
      fSha256: string;
      fRelease: TRelease;
      fAnswered, fGood: boolean;
      fLoaded: integer;    // percent; the thread writes only its own fields, it may outlive the update object
      function Get(const Url: string; Dest: TStream; Limit: int64): boolean;
      function Loading(Done, Total: int64): boolean;
    protected
      procedure Execute; override;
  end;

// a stand-in for GitHub on this computer, for tests
function TestServer: string;
begin
  Result := SysUtils.GetEnvironmentVariable('USDX_UPDATE_TEST');
  if Pos('http://127.0.0.1:', Result) <> 1 then
    Result := '';
end;

{$IFDEF MSWINDOWS}
function BCryptHash(hAlgorithm: Pointer; pbSecret: Pointer; cbSecret: ULONG; pbInput: Pointer; cbInput: ULONG; pbOutput: Pointer; cbOutput: ULONG): LONG; stdcall; external 'bcrypt.dll';

const
  BCRYPT_SHA256_ALG_HANDLE = $41;

function Sha256Of(M: TMemoryStream): string;
var
  Hash: array[0..31] of byte;
  B: byte;
begin
  Result := '';
  if BCryptHash(Pointer(BCRYPT_SHA256_ALG_HANDLE), nil, 0, M.Memory, M.Size, @Hash[0], SizeOf(Hash)) <> 0 then
    Exit;
  for B in Hash do
    Result := Result + LowerCase(IntToHex(B, 2));
end;

function TUpdateThread.Loading(Done, Total: int64): boolean;
begin
  if (fTarget <> '') and (Total > 0) then
    fLoaded := Done * 100 div Total;
  Result := not Terminated;
end;

// only https, or the test stand-in on this computer; nothing but 200 counts
function UpdateGet(const Url: string; Dest: TStream; Limit: int64; Progress: TWebProgress): boolean;
var
  Client: TWebClient;
  Host, Path: string;
  P, Port, Status: integer;
  Secure: boolean;
begin
  Result := false;
  Secure := true;
  Port := 443;
  if Pos('https://', Url) = 1 then
    Host := Copy(Url, 9, MaxInt)
  else if (TestServer <> '') and (Pos(TestServer, Url) = 1) then
  begin
    Host := Copy(Url, 8, MaxInt);
    Secure := false;
  end
  else
    Exit;
  P := Pos('/', Host);
  if P = 0 then
    Exit;
  Path := Copy(Host, P, MaxInt);
  SetLength(Host, P - 1);
  P := Pos(':', Host);
  if P > 0 then
  begin
    Port := StrToIntDef(Copy(Host, P + 1, MaxInt), 0);
    SetLength(Host, P - 1);
  end;
  if (Port <= 0) or (Port > 65535) then
    Exit;
  Client := TWebClient.Create('UltraStar-2027', true);
  try
    Result := Client.Ask('GET', Host, Port, Secure, Path, '', '', Timeouts(5000, 10000, 15000, 15000),
      Dest, Limit, Status, Progress) and (Status = 200);
  finally
    Client.Free;
  end;
end;
{$ELSE}
function Sha256Of(M: TMemoryStream): string;
begin
  Result := '';
end;

function UpdateGet(const Url: string; Dest: TStream; Limit: int64; Progress: TWebProgress): boolean;
begin
  Result := false; // there is no installer for other systems
end;
{$ENDIF}

function TUpdateThread.Get(const Url: string; Dest: TStream; Limit: int64): boolean;
begin
  Result := not Terminated and UpdateGet(Url, Dest, Limit, Loading);
end;

procedure TUpdateThread.Execute;
var
  M: TMemoryStream;
  S: RawByteString;
begin
  M := TMemoryStream.Create;
  try
    try
      if fTarget = '' then
      begin
        fAnswered := Get(fUrl, M, MAX_JSON);
        SetString(S, PAnsiChar(M.Memory), M.Size);
        fGood := fAnswered and ReadRelease(S, fHome, fRelease);
      end
      else if Get(fUrl, M, MAX_SETUP) and (Sha256Of(M) = fSha256) then
      begin
        ForceDirectories(ExtractFileDir(fTarget));
        M.SaveToFile(fTarget);
        fGood := true;
      end;
    except
      fGood := false; // full disk and the like
    end;
  finally
    M.Free;
  end;
end;

// ---------------------------------------------------------------- the update

constructor TUpdate.Create;
var
  Name: IPath;
  F: TMemIniFile;
begin
  {$IFDEF MSWINDOWS}
  Name := Platform.GetExecutionDir.Append('update.ini');
  if Name.IsFile then
  begin
    F := TMemIniFile.Create(Name.ToNative);
    fRepo := Trim(F.ReadString('Update', 'Repo', ''));
    F.Free;
  end;
  {$ENDIF}
  if (SysUtils.GetEnvironmentVariable('USDX_HIDDEN') <> '') and (TestServer = '') then
    fRepo := '';
  Apply;
end;

destructor TUpdate.Destroy;
{$IFDEF MSWINDOWS}
var
  Dir: string;
{$ENDIF}
begin
  if Assigned(fThread) then
  begin
    // a slow network must not hold up the end of the game: the program ends, and the thread with it
    fThread.Terminate;
    if fThread.Finished then
      fThread.Free;
  end;
  {$IFDEF MSWINDOWS}
  if fState = usReady then
  begin
    Dir := ExcludeTrailingPathDelimiter(Platform.GetExecutionDir.ToUTF8);
    ShellExecuteW(0, nil, PWideChar(UTF8Decode(fFile)),
      PWideChar(UTF8Decode('/SILENT /SUPPRESSMSGBOXES /NORESTART /UPDATE=1 /DIR="' + Dir + '"')), nil, SW_SHOWNORMAL);
  end;
  {$ENDIF}
  inherited;
end;

function TUpdate.Possible: boolean;
begin
  Result := fRepo <> '';
end;

procedure TUpdate.Apply;
begin
  if Possible and (Ini.Updates > 0) then
  begin
    if (fState = usNone) and (fThread = nil) and
      ((TestServer <> '') or (Ini.UpdateChecked <> FormatDateTime('yyyy-mm-dd', Date))) then
      Check;
  end
  else if fState in [usFound, usFailed] then
    fState := usNone;
end;

procedure TUpdate.Check;
var
  T: TUpdateThread;
begin
  T := TUpdateThread.Create(true);
  if TestServer <> '' then
  begin
    T.fUrl := TestServer + '/release.json';
    T.fHome := TestServer + '/';
  end
  else
  begin
    T.fUrl := 'https://api.github.com/repos/' + fRepo + '/releases/latest';
    T.fHome := 'https://github.com/' + fRepo + '/releases/download/';
  end;
  fThread := T;
  T.Start;
end;

procedure TUpdate.Load;
var
  T: TUpdateThread;
begin
  if not (fState in [usFound, usFailed]) or Assigned(fThread) then
    Exit;
  fFile := IncludeTrailingPathDelimiter(GetTempDir(false)) + 'UltraStar-2027-Update' + PathDelim + 'Setup-' + fRelease.Version + '.exe';
  T := TUpdateThread.Create(true);
  T.fUrl := fRelease.Url;
  T.fSha256 := fRelease.Sha256;
  T.fTarget := fFile;
  fThread := T;
  fState := usLoading;
  T.Start;
end;

procedure TUpdate.Tick;
var
  T: TUpdateThread;
begin
  if (fThread = nil) or not fThread.Finished then
    Exit;
  T := TUpdateThread(fThread);
  fThread := nil;
  if T.fTarget <> '' then
  begin
    if T.fGood then
      fState := usReady
    else
      fState := usFailed;
    Log.LogStatus('Update loaded: ' + BoolToStr(T.fGood, true), cSource);
  end
  else if T.fGood and NewerVersion(T.fRelease.Version, FORK_VERSION) then
  begin
    // asked again at the next start, so the hint stays
    fRelease := T.fRelease;
    if Ini.Updates > 0 then
      fState := usFound;
    Log.LogStatus('New version ' + fRelease.Version, cSource);
  end
  else if T.fAnswered then
  begin
    Ini.UpdateChecked := FormatDateTime('yyyy-mm-dd', Date);
    Ini.SaveValue('Game', 'UpdateChecked', Ini.UpdateChecked);
  end;
  T.Free;
end;

function TUpdate.Loaded: integer;
begin
  Result := 0;
  if Assigned(fThread) then
    Result := TUpdateThread(fThread).fLoaded;
end;

function TUpdate.Line: UTF8String;
begin
  case fState of
    usFound: Result := Format(Language.Translate('UI_UPDATE_FOUND'), [fRelease.Version]);
    usLoading: Result := Format(Language.Translate('UI_UPDATE_LOADING'), [Loaded]);
    usReady: Result := Language.Translate('UI_UPDATE_READY');
    usFailed: Result := Language.Translate('UI_UPDATE_FAILED');
  else
    Result := '';
  end;
end;

end.
