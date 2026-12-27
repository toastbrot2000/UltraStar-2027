// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UPhone;

{*
 * Phones as remote controls. Guests scan a QR code on the TV, look for songs
 * and wish for them; the host's phone may also steer the game and decides
 * which wishes go into the queue.
 *
 * A small web server in the home network, off until it is turned on in the
 * settings. Every question needs one of two random keys: the guests' key is in
 * the QR code, the host's only in a second code that the TV shows on request.
 * Both change whenever the game starts or somebody asks for new ones.
 *
 * As with the second screen the server never touches the game: it hands out
 * texts that the main thread has prepared and leaves commands for Tick.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  SyncObjs,
  UPhoneAccess;

type
  TWish = class
    ID: integer;
    Song: integer;          // number of the song, see TCompanion.SongAt
    Name: UTF8String;       // what the guest typed, may be empty
    By: string;             // the device that wished, chosen by the page
    Address: string;        // where it came from, for the limits
    Time: QWord;
    Votes: integer;         // everybody who wished for it, the first one included
    Names: TStringList;     // their names, as far as they gave one
    Devices: string;        // ,device,device, of all of them
    constructor Create;
    destructor Destroy; override;
  end;

  TPhone = class
    private
      fServer: TThread;
      fRelay: TThread;
      fRoot: UTF8String;
      fStopping: boolean;
      fLimits: TPhoneLimits;
      fRelayRoom: string;           // inside the lock, '' = not connected
      fRelayCode: string;           // inside the lock: the short code for the guests, '' = none
      fUseRelay: boolean;           // the TV shows the relay's address
      fLock: TCriticalSection;
      // shared with the server, only inside the lock
      fGuestKey, fHostKey: string;
      fCoverKey: string;            // only for pictures, which cannot send a header
      fCommands: TStringList;       // role + #9 + address + #9 + id + #9 + json
      fResults: TStringList;        // id=result
      fTaken, fDone: integer;
      fState, fLibrary: RawByteString;
      fHostState: RawByteString;    // only for the host: singers and microphones
      fMics: integer;
      fNextMics: QWord;
      fSeen, fHostSeen: QWord;
      fDevices: TStringList;        // address=last time
      // main thread
      fAddresses: TStringList;
      fAddress: integer;
      fLibraryVersion: integer;
      fNextState: QWord;
      fNextID: integer;
      fShowHost: QWord;             // the TV shows the host's code until then
      fFailed: boolean;
      procedure TurnOn;
      procedure TurnOff;
      procedure NewKeys;
      procedure FindAddresses;
      procedure BuildLibrary;
      procedure BuildState;
      function Wish(const Address: string; Song: integer; const Name, By: UTF8String): string;
      function Accept(ID: integer; First: boolean; const Who: string): string;
      procedure PressKey(const Name: string);
      procedure SetRelayRoom(const Room: string); // from the relay's thread
      procedure SetRelayCode(const Code: string); // from the relay's thread
      function GuestKey: string;                  // from the relay's thread
      function RelayRoom: string;
      function OverInternetLocked: boolean;
      function RelayBase: string;
    public
      Wishes: TList; // of TWish, oldest first
      constructor Create;
      destructor Destroy; override;
      procedure Tick;           // every picture
      procedure Apply;          // after the setting has changed
      function IsOn: boolean;
      function Ready: boolean;  // the server answers
      function Failed: boolean; // no port could be opened
      function Port: integer;
      function Address: string; // '' = no network found
      function AddressCount: integer;
      procedure NextAddress;
      function GuestUrl: string;
      function GuestCode: string; // the short code guests may type instead, '' = none
      function CodeWhere: string; // where they type it: the relay's address without https://
      function HostUrl: string;
      procedure Renew;          // new keys, everybody has to scan again
      procedure Keys(out Guest, Host, Cover: string); // what the codes carry, for the tests
      procedure ShowHost;
      function HostShown: boolean;
      function HostJoined: boolean; // the host's phone asked within the last minute
      function Devices: integer;    // phones seen within the last minute
      function Run(Role: TPhoneRole; const Address, Line: string): string; // a command of a phone, the answer for it
      function Answer(const C: TCall): TAnswer; // any thread
      function Where: string;   // what the TV shows below the code, '' = nowhere to go
      function OverInternet: boolean;
      function Connecting: boolean; // the TV waits for the relay
  end;

var
  Phone: TPhone = nil;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  WinSock2,
  {$ENDIF}
  sdl2,
  Math,
  SysUtils,
  Sockets,
  fphttpserver,
  httpdefs,
  UPhoneRelay,
  UWebServer,
  fpjson,
  jsonparser,
  UCanvas,
  UCompanion,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  ULog,
  UMenu,
  UMusic,
  UNote,
  UParty,
  UPath,
  UPlatform,
  UScreenMain,
  UScreenSingController,
  USong,
  USongArt,
  UProfiles,
  UScreenPlayers,
  UUIScreen;

const
  FIRST_PORT = 8127;
  PORTS = 20;
  KEY_BYTES = 16;         // 128 bits
  SEEN_MS = 60000;
  ACTIVE_MS = 10000;
  STATE_MS = 700;
  HOST_SHOWN_MS = 120000;
  MAX_WISHES = 40;
  MAX_WISHES_EACH = 5;
  MAX_WISHES_HOME = 20; // through the relay a whole Wi-Fi has one address
  WISH_GAP_MS = 3000;
  // connections: they are opened before anybody may ask for a key
  MAX_OPEN_EACH = 40;   // in CONNECT_WINDOW_MS
  MAX_OPEN_ALL = 120;
  CONNECT_WINDOW_MS = 5000;
  SOCKET_TIMEOUT_MS = 5000;
  WAIT_ON_CLOSE_MS = 7000;

type
  TPhoneServer = class(TWebServer)
    private
      fOwner: TPhone;
    protected
      procedure Request(Req: TFPHTTPConnectionRequest; Res: TFPHTTPConnectionResponse); override;
  end;

// ---------------------------------------------------------------- helpers

function IsSinging: boolean;
begin
  Result := (Display.CurrentScreen = @ScreenSing) and (Display.NextScreen = nil) and not ScreenSing.FadeOut;
end;

// the party's own screens, from choosing the people to the podium, with its questions
function InParty: boolean;
begin
  Result := (Display.NextScreen = nil) and ((Display.CurrentScreen = @ScreenParty) or
    (Party.Running and (Display.CurrentScreen = @ScreenReview)));
end;

// ---------------------------------------------------------------- server

procedure TPhoneServer.Request(Req: TFPHTTPConnectionRequest; Res: TFPHTTPConnectionResponse);
var
  C: TCall;
  A: TAnswer;
begin
  Res.SetCustomHeader('X-Content-Type-Options', 'nosniff');
  Res.SetCustomHeader('Referrer-Policy', 'no-referrer');
  Res.SetCustomHeader('Connection', 'close');
  C.Who := Req.RemoteAddress;
  if (C.Who = '') and Assigned(Req.Connection) then
    C.Who := NetAddrToStr(Req.Connection.Socket.RemoteAddress.sin_addr);
  if SysUtils.GetEnvironmentVariable('USDX_PHONE_TESTKEYS') = '1' then
    Log.LogStatus('From ' + C.Who, 'TPhone');
  if not HostAllowed(Req.Host) then
  begin
    Res.Code := 403;
    Exit;
  end;
  C.Method := Req.Method;
  C.Url := Req.URL;
  C.Key := Req.GetCustomHeader('X-Key');
  C.Body := '';
  if C.Method = 'POST' then
    C.Body := Req.Content;
  A := fOwner.Answer(C);
  Res.Code := A.Code;
  if A.Page then
    Res.SetCustomHeader('Content-Security-Policy', PAGE_POLICY);
  if A.Cache > 0 then
    Res.SetCustomHeader('Cache-Control', 'private, max-age=' + IntToStr(A.Cache))
  else if A.Kind <> '' then
    Res.SetCustomHeader('Cache-Control', 'no-store');
  if A.FileName <> '' then
    SendFile(Res, A.FileName, A.Kind, '', MAX_COVER_BYTES)
  else
  begin
    if A.Kind <> '' then
      Res.ContentType := A.Kind;
    Res.Content := A.Body;
  end;
end;

// ---------------------------------------------------------------- phone

// the same for both ways in: the home network and the relay
function TPhone.Answer(const C: TCall): TAnswer;
var
  Url, Query, Line: string;
  Role: TPhoneRole;
  Body: RawByteString;
  I, Mine, Number: integer;
  Deadline: QWord;
  Ready_, Cover: boolean;
  Small: UTF8String;
begin
  Result.Code := 200;
  Result.Kind := '';
  Result.Cache := 0;
  Result.Page := false;
  Result.FileName := '';
  Result.Body := '';
  Url := C.Url;
  Query := '';
  I := Pos('?', Url);
  if I > 0 then
  begin
    Query := Copy(Url, I + 1, 200);
    SetLength(Url, I - 1);
  end;
  if (Length(Url) > 200) or (Copy(Url, 1, 1) <> '/') then
  begin
    Result.Code := 404;
    Exit;
  end;
  Cover := Copy(Url, 1, 11) = '/api/cover/';
  if not fLimits.Allow(C.Who, Cover, false) then
  begin
    Result.Code := 429;
    Exit;
  end;

  if (Url = '/') or (Url = '/index.html') then
  begin
    Result.Page := true;
    Result.Kind := 'text/html; charset=utf-8';
    Result.FileName := fRoot + 'phone/index.html';
    Exit;
  end;
  if Url = '/font' then
  begin
    Result.Kind := 'font/ttf';
    Result.Cache := 86400;
    Result.FileName := fRoot + 'fonts/Archivo/Archivo.ttf';
    Exit;
  end;
  if Copy(Url, 1, 5) <> '/api/' then
  begin
    Result.Code := 404;
    Exit;
  end;

  // pictures cannot send a header: they carry their own key, which opens nothing else
  fLock.Acquire;
  try
    if Cover then
    begin
      Role := prNone;
      if (Copy(Query, 1, 2) = 'k=') and SameKey(Copy(Query, 3, 64), fCoverKey) then
        Role := prGuest;
    end
    else
      Role := KeyRole(C.Key, fGuestKey, fHostKey);
  finally
    fLock.Release;
  end;
  if Role = prNone then
  begin
    fLimits.Allow(C.Who, false, true);
    Result.Code := 403;
    Result.Kind := 'application/json';
    Result.Body := '{"error":"key"}';
    Exit;
  end;

  if Cover then
  begin
    Number := StrToIntDef(Copy(Url, 12, 9), -1);
    if (C.Method = 'GET') and (Number >= 0) then
      Result.FileName := Companion.CoverOf(Number);
    if Result.FileName = '' then
    begin
      Result.Code := 404;
      Exit;
    end;
    // the game keeps small copies, a tenth of the size: much faster on phones
    Small := SmallCover(Result.FileName);
    if Small <> '' then
      Result.FileName := Small
    // a song may name any file of this computer as its cover
    else if not IsPicture(Result.FileName) then
    begin
      Result.FileName := '';
      Result.Code := 404;
      Exit;
    end;
    Result.Kind := KindOf(Result.FileName);
    Result.Cache := 86400;
    Exit;
  end;

  Result.Kind := 'application/json';
  if (Url = '/api/state') or (Url = '/api/songs') then
  begin
    fLock.Acquire;
    try
      if Url = '/api/songs' then
        Body := fLibrary
      else if Role = prHost then
        Body := '{"role":"host","ck":"' + fCoverKey + '","state":' + fState + ',"host":' + fHostState + '}'
      else
        Body := '{"role":"guest","ck":"' + fCoverKey + '","state":' + fState + '}';
      fSeen := GetTickCount64;
      if Role = prHost then
        fHostSeen := fSeen;
      fDevices.Values[C.Who] := IntToStr(fSeen);
    finally
      fLock.Release;
    end;
    Result.Body := Body;
    Exit;
  end;

  // a website elsewhere cannot send this header without asking first, and
  // nobody here says yes
  if (Url = '/api/do') and (C.Method = 'POST') and (C.Key <> '') then
  begin
    Line := C.Body;
    if (Length(Line) = 0) or (Length(Line) > MAX_BODY) then
    begin
      Result.Code := 413;
      Exit;
    end;
    fLock.Acquire;
    try
      if fCommands.Count > 50 then
      begin
        Result.Code := 429;
        Exit;
      end;
      Inc(fTaken);
      Mine := fTaken;
      if Role = prHost then
        fCommands.Add('h'#9 + C.Who + #9 + IntToStr(Mine) + #9 + Line)
      else
        fCommands.Add('g'#9 + C.Who + #9 + IntToStr(Mine) + #9 + Line);
      fSeen := GetTickCount64;
    finally
      fLock.Release;
    end;
    Deadline := GetTickCount64 + 1500;
    Body := '';
    repeat
      Sleep(10);
      fLock.Acquire;
      try
        Ready_ := fDone >= Mine;
        if Ready_ then
        begin
          I := fResults.IndexOfName(IntToStr(Mine));
          if I >= 0 then
          begin
            Body := fResults.ValueFromIndex[I];
            fResults.Delete(I);
          end;
        end;
      finally
        fLock.Release;
      end;
    until Ready_ or fStopping or (GetTickCount64 > Deadline);
    if Body = '' then
      Body := 'wait';
    Result.Body := '{"r":"' + Body + '"}';
    Exit;
  end;
  Result.Code := 404;
  Result.Kind := '';
end;


constructor TPhone.Create;
begin
  fLock := SyncObjs.TCriticalSection.Create;
  fCommands := TStringList.Create;
  fResults := TStringList.Create;
  fDevices := TStringList.Create;
  fAddresses := TStringList.Create;
  fLimits := TPhoneLimits.Create;
  Wishes := TList.Create;
  fState := '{}';
  fHostState := '{}';
  fLibrary := '{"v":0,"songs":[]}';
  fLibraryVersion := -1;
  if IsOn then
    TurnOn;
end;

destructor TPhone.Destroy;
var
  I: integer;
begin
  TurnOff;
  for I := 0 to Wishes.Count - 1 do
    TWish(Wishes[I]).Free;
  Wishes.Free;
  fCommands.Free;
  fResults.Free;
  fDevices.Free;
  fAddresses.Free;
  fLimits.Free;
  fLock.Free;
  inherited;
end;

function TPhone.IsOn: boolean;
begin
  Result := Ini.Phone > 0;
end;

procedure TPhone.Apply;
begin
  if IsOn then
    TurnOn
  else
    TurnOff;
end;

procedure TPhone.NewKeys;
begin
  fLock.Acquire;
  try
    fGuestKey := RandomHex(KEY_BYTES);
    fCoverKey := RandomHex(KEY_BYTES);
    fHostKey := RandomHex(KEY_BYTES);
    // the code led to the old key; the relay sends a new one
    fRelayCode := '';
    fDevices.Clear;
    fHostSeen := 0;
    // only the automatic tests need to know them
    if SysUtils.GetEnvironmentVariable('USDX_PHONE_TESTKEYS') = '1' then
      Log.LogStatus('Keys ' + fGuestKey + ' ' + fHostKey, 'TPhone');
  finally
    fLock.Release;
  end;
end;

procedure TPhone.TurnOn;
var
  S: TPhoneServer;
begin
  if Assigned(fServer) then
    Exit;
  NewKeys;
  FindAddresses;
  fFailed := false;
  fStopping := false;
  fRoot := Platform.GetGameSharedPath.AppendPathDelim.ToUTF8;
  S := TPhoneServer.Create('TPhone', 'USDX_PHONE_PORT', FIRST_PORT, PORTS);
  S.fOwner := Self;
  S.MaxBody := MAX_BODY;
  S.MaxOpenEach := MAX_OPEN_EACH;
  S.MaxOpenAll := MAX_OPEN_ALL;
  S.ConnectWindow := CONNECT_WINDOW_MS;
  S.SocketTimeout := SOCKET_TIMEOUT_MS;
  // test runs stay on this computer, Windows would ask about the firewall
  S.Bind := SysUtils.GetEnvironmentVariable('USDX_PHONE_BIND');
  if S.Bind = '' then
  begin
    if SysUtils.GetEnvironmentVariable('USDX_HIDDEN') = '1' then
      S.Bind := '127.0.0.1'
    else
      S.Bind := '0.0.0.0';
  end;
  fServer := S;
  fServer.Start;
  Log.LogStatus('Phones may join', 'TPhone');
  fUseRelay := false;
  if (Ini.PhoneRelay <> '') and (Ini.PhoneRelayToken <> '') then
  begin
    fRelay := TPhoneRelay.Create(Answer, SetRelayRoom, GuestKey, SetRelayCode, Ini.PhoneRelay, Ini.PhoneRelayToken);
    fRelay.Start;
    fUseRelay := true;
  end;
end;

procedure TPhone.TurnOff;
begin
  if fServer = nil then
    Exit;
  fStopping := true;
  if Assigned(fRelay) then
  begin
    TPhoneRelay(fRelay).Stop;
    fRelay.WaitFor;
    FreeAndNil(fRelay);
  end;
  // connections live in their own threads and still use this object: Stop
  // ends them and waits until the last one is gone
  TPhoneServer(fServer).Stop(WAIT_ON_CLOSE_MS);
  fFailed := TPhoneServer(fServer).Failed;
  FreeAndNil(fServer);
  fLock.Acquire;
  try
    fGuestKey := '';
    fHostKey := '';
    fCoverKey := '';
    fRelayRoom := '';
    fRelayCode := '';
    fCommands.Clear;
    fTaken := fDone;
    fResults.Clear;
  finally
    fLock.Release;
  end;
end;

procedure TPhone.Renew;
begin
  NewKeys;
  fShowHost := 0;
end;

procedure TPhone.Keys(out Guest, Host, Cover: string);
begin
  fLock.Acquire;
  try
    Guest := fGuestKey;
    Host := fHostKey;
    Cover := fCoverKey;
  finally
    fLock.Release;
  end;
end;

function TPhone.Ready: boolean;
begin
  if fUseRelay then
    Result := OverInternet
  else
    Result := Assigned(fServer) and (TPhoneServer(fServer).Port > 0);
end;

function TPhone.Failed: boolean;
begin
  Result := fFailed or (Assigned(fServer) and TPhoneServer(fServer).Failed);
end;

function TPhone.Port: integer;
begin
  Result := 0;
  if Assigned(fServer) then
    Result := TPhoneServer(fServer).Port;
end;

// the computer's own addresses in the network, the one towards the internet first
procedure TPhone.FindAddresses;

  procedure Add(const A: string);
  begin
    if (A = '') or (Copy(A, 1, 4) = '127.') or (Copy(A, 1, 8) = '169.254.') or (A = '0.0.0.0') then
      Exit;
    if fAddresses.IndexOf(A) < 0 then
      fAddresses.Add(A);
  end;

var
  S: TSocket;
  Addr: TInetSockAddr;
  Len: TSockLen;
  {$IFDEF MSWINDOWS}
  Name: array[0..255] of AnsiChar;
  Host: PHostEnt;
  List: ^PInAddr;
  {$ENDIF}
begin
  fAddresses.Clear;
  fAddress := 0;
  // no packet leaves: connecting only asks the system which way it would go
  S := fpSocket(AF_INET, SOCK_DGRAM, 0);
  if S <> TSocket(-1) then
  begin
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(53);
    Addr.sin_addr := StrToNetAddr('192.0.2.1');
    if fpConnect(S, @Addr, SizeOf(Addr)) = 0 then
    begin
      Len := SizeOf(Addr);
      if fpGetSockName(S, @Addr, @Len) = 0 then
        Add(NetAddrToStr(Addr.sin_addr));
    end;
    CloseSocket(S);
  end;
  {$IFDEF MSWINDOWS}
  if WinSock2.gethostname(@Name[0], SizeOf(Name)) = 0 then
  begin
    Host := WinSock2.gethostbyname(@Name[0]);
    if Assigned(Host) and (Host^.h_addrtype = AF_INET) then
    begin
      List := Pointer(Host^.h_addr_list);
      while Assigned(List^) do
      begin
        Add(NetAddrToStr(in_addr(List^^)));
        Inc(List);
      end;
    end;
  end;
  {$ENDIF}
end;

function TPhone.Address: string;
begin
  Result := '';
  if fAddresses.Count > 0 then
    Result := fAddresses[fAddress mod fAddresses.Count];
end;

procedure TPhone.SetRelayRoom(const Room: string);
begin
  fLock.Acquire;
  try
    fRelayRoom := Room;
  finally
    fLock.Release;
  end;
end;

procedure TPhone.SetRelayCode(const Code: string);
begin
  fLock.Acquire;
  try
    fRelayCode := Code;
  finally
    fLock.Release;
  end;
end;

function TPhone.GuestKey: string;
begin
  fLock.Acquire;
  try
    Result := fGuestKey;
  finally
    fLock.Release;
  end;
end;

function TPhone.GuestCode: string;
begin
  fLock.Acquire;
  try
    Result := '';
    if OverInternetLocked then
      Result := fRelayCode;
  finally
    fLock.Release;
  end;
end;

function TPhone.CodeWhere: string;
begin
  Result := RelayBase;
  if Pos('://', Result) > 0 then
    Delete(Result, 1, Pos('://', Result) + 2);
end;

function TPhone.RelayRoom: string;
begin
  fLock.Acquire;
  try
    Result := fRelayRoom;
  finally
    fLock.Release;
  end;
end;

function TPhone.OverInternetLocked: boolean;
begin
  Result := fUseRelay and Assigned(fRelay) and (fRelayRoom <> '');
end;

// the relay's address as the phones open it, without '/' at the end
function TPhone.RelayBase: string;
begin
  Result := Trim(Ini.PhoneRelay);
  while (Result <> '') and (Result[Length(Result)] = '/') do
    SetLength(Result, Length(Result) - 1);
end;

function TPhone.OverInternet: boolean;
begin
  Result := fUseRelay and Assigned(fRelay) and (RelayRoom <> '');
end;

function TPhone.Connecting: boolean;
begin
  Result := fUseRelay and Assigned(fRelay) and (RelayRoom = '');
end;

function TPhone.AddressCount: integer;
begin
  Result := fAddresses.Count;
  if Assigned(fRelay) then
    Inc(Result);
end;

// home network addresses one after the other, then the relay
procedure TPhone.NextAddress;
begin
  if fUseRelay then
  begin
    fUseRelay := false;
    fAddress := 0;
    if fAddresses.Count = 0 then
      FindAddresses;
  end
  else if fAddresses.Count = 0 then
  begin
    FindAddresses;
    fUseRelay := Assigned(fRelay) and (fAddresses.Count = 0);
  end
  else if (fAddress + 1 >= fAddresses.Count) and Assigned(fRelay) then
    fUseRelay := true
  else
    fAddress := (fAddress + 1) mod fAddresses.Count;
end;

function TPhone.Where: string;
var
  Secure: boolean;
  Host, Prefix: string;
  Port_: integer;
begin
  Result := '';
  if OverInternet then
  begin
    if SplitRelayUrl(Ini.PhoneRelay, Secure, Host, Port_, Prefix) then
      Result := Host;
  end
  else if not fUseRelay and (Port > 0) and (Address <> '') then
    Result := Format('%s:%d', [Address, Port]);
end;

function TPhone.GuestUrl: string;
begin
  Result := '';
  fLock.Acquire;
  try
    if OverInternetLocked then
      Result := Format('%s/r/%s/#g=%s', [RelayBase, fRelayRoom, fGuestKey])
    else if not fUseRelay and (Port > 0) and (Address <> '') then
      Result := Format('http://%s:%d/#g=%s', [Address, Port, fGuestKey]);
  finally
    fLock.Release;
  end;
end;

function TPhone.HostUrl: string;
begin
  Result := '';
  fLock.Acquire;
  try
    if OverInternetLocked then
      Result := Format('%s/r/%s/#h=%s', [RelayBase, fRelayRoom, fHostKey])
    else if not fUseRelay and (Port > 0) and (Address <> '') then
      Result := Format('http://%s:%d/#h=%s', [Address, Port, fHostKey]);
  finally
    fLock.Release;
  end;
end;

procedure TPhone.ShowHost;
begin
  if HostShown then
    fShowHost := 0
  else
    fShowHost := GetTickCount64 + HOST_SHOWN_MS;
end;

function TPhone.HostShown: boolean;
begin
  Result := GetTickCount64 < fShowHost;
end;

function TPhone.HostJoined: boolean;
begin
  fLock.Acquire;
  try
    Result := (fHostSeen > 0) and (GetTickCount64 - fHostSeen < SEEN_MS);
  finally
    fLock.Release;
  end;
end;

function TPhone.Devices: integer;
var
  I: integer;
  Now_: QWord;
begin
  Result := 0;
  Now_ := GetTickCount64;
  fLock.Acquire;
  try
    for I := fDevices.Count - 1 downto 0 do
      if Now_ - StrToQWordDef(fDevices.ValueFromIndex[I], 0) < SEEN_MS then
        Inc(Result)
      else
        fDevices.Delete(I);
  finally
    fLock.Release;
  end;
end;

// ---------------------------------------------------------------- what the phones see

procedure TPhone.BuildLibrary;
var
  Whole, O: TJSONObject;
  All: TJSONArray;
  I: integer;
  Song: TSong;
  Text: RawByteString;
begin
  Companion.Refresh;
  fLibraryVersion := Companion.Version;
  Whole := TJSONObject.Create;
  try
    Whole.Add('v', fLibraryVersion);
    All := TJSONArray.Create;
    Whole.Add('songs', All);
    for I := 0 to Companion.SongCount - 1 do
    begin
      Song := Companion.SongAt(I);
      if Song = nil then
        Continue;
      O := TJSONObject.Create;
      All.Add(O);
      O.Add('id', I);
      O.Add('a', Song.Artist);
      O.Add('t', TitleOf(Song));
      if Song.Year > 0 then
        O.Add('y', Song.Year);
      if Companion.CoverOf(I) <> '' then
        O.Add('c', 1);
      if Song.isDuet then
        O.Add('d', 1);
      O.Add('k', Song.LanguageASCII + ' ' + Song.GenreASCII);
    end;
    Text := Whole.AsJSON;
  finally
    Whole.Free;
  end;
  fLock.Acquire;
  try
    fLibrary := Text;
  finally
    fLock.Release;
  end;
end;

// most votes first, then the older wish
function MoreVotes(A, B: Pointer): integer;
begin
  Result := TWish(B).Votes - TWish(A).Votes;
  if Result = 0 then
    Result := TWish(A).ID - TWish(B).ID;
end;

procedure TPhone.BuildState;
var
  O, Part, Item: TJSONObject;
  List: TJSONArray;
  S: PMenu;
  Name: string;
  I: integer;
  W: TWish;
  Q: TQueued;
  Text, Host: RawByteString;
  Sorted: TList;
  Names: TJSONArray;
  Who: TJSONObject;
  K: integer;
  P: TProfile;
  Parts: TStringList;
begin
  O := TJSONObject.Create;
  try
    O.Add('v', fLibraryVersion);
    O.Add('lang', ILanguage[Ini.Language]);
    O.Add('focus', '#' + IntToHex(Round(EnsureRange(FocusColor.R, 0, 1) * 255), 2) + IntToHex(Round(EnsureRange(FocusColor.G, 0, 1) * 255), 2) +
      IntToHex(Round(EnsureRange(FocusColor.B, 0, 1) * 255), 2));
    S := Display.CurrentScreen;
    if Assigned(Display.NextScreen) then
      S := Display.NextScreen;
    if Party.Running then
      Name := 'party'
    else if S = @ScreenSing then
      Name := 'sing'
    else if Companion.CanStart then
      Name := 'idle'
    else
      Name := 'busy';
    O.Add('screen', Name);
    if (S = @ScreenSing) and Assigned(CurrentSong) and IsSinging then
    begin
      Part := TJSONObject.Create;
      O.Add('now', Part);
      Part.Add('a', CurrentSong.Artist);
      Part.Add('t', TitleOf(CurrentSong));
      Part.Add('pos', Max(0, Round(LyricsState.GetCurrentTime)));
      Part.Add('len', Max(0, Round(LyricsState.TotalTime)));
      Part.Add('paused', ScreenSing.Paused);
    end;
    List := TJSONArray.Create;
    O.Add('queue', List);
    for I := 0 to Min(Companion.Queue.Count, 20) - 1 do
    begin
      Q := TQueued(Companion.Queue[I]);
      Item := TJSONObject.Create;
      List.Add(Item);
      Item.Add('q', Q.ID);
      Item.Add('song', Q.Song);
    end;
    List := TJSONArray.Create;
    O.Add('wishes', List);
    Sorted := TList.Create;
    try
      Sorted.Assign(Wishes);
      Sorted.Sort(@MoreVotes);
      for I := 0 to Sorted.Count - 1 do
      begin
        W := TWish(Sorted[I]);
        Item := TJSONObject.Create;
        List.Add(Item);
        Item.Add('id', W.ID);
        Item.Add('song', W.Song);
        Item.Add('n', W.Votes);
        Names := TJSONArray.Create;
        Item.Add('names', Names);
        for K := 0 to W.Names.Count - 1 do
          Names.Add(W.Names[K]);
      end;
    finally
      Sorted.Free;
    end;
    Text := O.AsJSON;
  finally
    O.Free;
  end;

  // names of the players only go to the host
  if GetTickCount64 >= fNextMics then
  begin
    fMics := MicCount;
    fNextMics := GetTickCount64 + 5000;
  end;
  O := TJSONObject.Create;
  try
    O.Add('mics', fMics);
    List := TJSONArray.Create;
    O.Add('players', List);
    for I := 0 to Min(Profiles.Count, 24) - 1 do
    begin
      P := Profiles.Get(I);
      Item := TJSONObject.Create;
      List.Add(Item);
      Item.Add('id', P.ID);
      Item.Add('name', P.Name);
      Item.Add('color', '#' + IntToHex(Round(EnsureRange(P.Col.R, 0, 1) * 255), 2) + IntToHex(Round(EnsureRange(P.Col.G, 0, 1) * 255), 2) +
        IntToHex(Round(EnsureRange(P.Col.B, 0, 1) * 255), 2));
    end;
    List := TJSONArray.Create;
    O.Add('last', List);
    Parts := TStringList.Create;
    try
      Parts.CommaText := Ini.LastSingers;
      for I := 0 to Min(Parts.Count, 6) - 1 do
        List.Add(StrToIntDef(Parts[I], 0));
    finally
      Parts.Free;
    end;
    Who := TJSONObject.Create;
    O.Add('who', Who);
    for I := 0 to Min(Companion.Queue.Count, 20) - 1 do
    begin
      Q := TQueued(Companion.Queue[I]);
      Names := TJSONArray.Create;
      Who.Add(IntToStr(Q.ID), Names);
      for K := 0 to High(Q.Singers) do
        Names.Add(Q.Singers[K]);
    end;
    Host := O.AsJSON;
  finally
    O.Free;
  end;
  fLock.Acquire;
  try
    fState := Text;
    fHostState := Host;
  finally
    fLock.Release;
  end;
end;

// ---------------------------------------------------------------- commands

constructor TWish.Create;
begin
  inherited;
  Names := TStringList.Create;
end;

destructor TWish.Destroy;
begin
  Names.Free;
  inherited;
end;

// a wish for a song that somebody wished for already counts as a vote
function TPhone.Wish(const Address: string; Song: integer; const Name, By: UTF8String): string;
var
  I, Mine, Home: integer;
  Last: QWord;
  W, Same: TWish;
  Shared: boolean;
begin
  if Companion.SongAt(Song) = nil then
    Exit('gone');
  for I := 0 to Companion.Queue.Count - 1 do
    if TQueued(Companion.Queue[I]).Song = Song then
      Exit('queued');
  Shared := (Copy(Address, 1, 6) = 'relay ') and (By <> '');
  Mine := 0;
  Home := 0;
  Last := 0;
  Same := nil;
  for I := 0 to Wishes.Count - 1 do
  begin
    W := TWish(Wishes[I]);
    if W.Song = Song then
      Same := W;
    if W.Address = Address then
      Inc(Home);
    if ((W.Address = Address) and not Shared) or ((By <> '') and (Pos(',' + By + ',', W.Devices) > 0)) then
    begin
      Inc(Mine);
      Last := Max(Last, W.Time);
    end;
  end;
  if Assigned(Same) and ((Same.Address = Address) and (By = '') or (By <> '') and (Pos(',' + By + ',', Same.Devices) > 0)) then
    Exit('dup');
  if (Last > 0) and (GetTickCount64 - Last < WISH_GAP_MS) then
    Exit('slow');
  if Assigned(Same) then
  begin
    if Same.Votes >= 50 then
      Exit('dup');
    Inc(Same.Votes);
    Same.Devices := Same.Devices + By + ',';
    if (Name <> '') and (Same.Names.Count < 6) and (Same.Names.IndexOf(Name) < 0) then
      Same.Names.Add(Name);
    Exit('voted');
  end;
  if Wishes.Count >= MAX_WISHES then
    Exit('full');
  if (Mine >= MAX_WISHES_EACH) or (Home >= MAX_WISHES_HOME) then
    Exit('many');
  W := TWish.Create;
  Inc(fNextID);
  W.ID := fNextID;
  W.Song := Song;
  W.Name := Name;
  W.By := By;
  W.Address := Address;
  W.Time := GetTickCount64;
  W.Votes := 1;
  W.Devices := ',' + By + ',';
  if Name <> '' then
    W.Names.Add(Name);
  Wishes.Add(W);
  Result := 'ok';
end;

// ,"who":[1,0,...] for the queue, from what the host chose; '' = as the game decides
function WhoOf(O: TJSONObject): string;
var
  D: TJSONData;
  I: integer;
begin
  Result := '';
  D := O.Find('who');
  if not (D is TJSONArray) or (D.Count = 0) then
    Exit;
  for I := 0 to Min(D.Count, 6) - 1 do
  begin
    if Result <> '' then
      Result := Result + ',';
    if TJSONArray(D).Items[I].JSONType = jtNumber then
      Result := Result + IntToStr(Max(0, TJSONArray(D).Items[I].AsInteger))
    else
      Result := Result + '0';
  end;
  Result := ',"who":[' + Result + ']';
end;

function TPhone.Accept(ID: integer; First: boolean; const Who: string): string;
var
  I, Before: integer;
  W: TWish;
begin
  for I := 0 to Wishes.Count - 1 do
  begin
    W := TWish(Wishes[I]);
    if W.ID = ID then
    begin
      Wishes.Delete(I);
      try
        Before := Companion.Queue.Count;
        Companion.Run(Format('{"cmd":"add","song":%d,"first":%s%s}', [W.Song, BoolToStr(First, 'true', 'false'), Who]));
        if Companion.Queue.Count > Before then
          Result := 'ok'
        else
          Result := 'gone';
      finally
        W.Free;
      end;
      Exit;
    end;
  end;
  Result := 'gone';
end;

procedure TPhone.PressKey(const Name: string);
var
  E: TSDL_Event;
  K: TSDL_Keycode;
begin
  // only where the game waits for a choice, in the party on all of its screens, and never out of
  // the main menu; leaving a party asks first
  if not (Companion.CanStart or IsSinging or InParty) then
    Exit;
  if (Name = 'back') and (Display.CurrentScreen = @ScreenMain) then
    Exit;
  if Name = 'up' then K := SDLK_UP
  else if Name = 'down' then K := SDLK_DOWN
  else if Name = 'left' then K := SDLK_LEFT
  else if Name = 'right' then K := SDLK_RIGHT
  else if Name = 'enter' then K := SDLK_RETURN
  else if Name = 'back' then K := SDLK_ESCAPE
  else
    Exit;
  FillChar(E, SizeOf(E), 0);
  E.type_ := SDL_KEYDOWN;
  E.key.state := 1;
  E.key.keysym.sym := K;
  E.key.keysym.scancode := SDL_GetScancodeFromKey(K);
  SDL_PushEvent(@E);
  E.type_ := SDL_KEYUP;
  E.key.state := 0;
  SDL_PushEvent(@E);
end;

function TPhone.Run(Role: TPhoneRole; const Address, Line: string): string;
var
  Data: TJSONData;
  O: TJSONObject;
  Cmd: string;
  I: integer;
begin
  Result := 'bad';
  Data := nil;
  try
    Data := GetJSON(Line);
  except
    Exit;
  end;
  try
    if not (Data is TJSONObject) then
      Exit;
    O := TJSONObject(Data);
    Cmd := O.Get('cmd', '');
    if Cmd = 'wish' then
      Exit(Wish(Address, O.Get('song', -1), CleanName(O.Get('name', '')), OnlyHex(O.Get('by', ''), 32)));

    // everything else is for the host only
    if Role <> prHost then
      Exit('denied');
    Result := 'ok';
    if Cmd = 'accept' then
      Result := Accept(O.Get('id', -1), O.Get('first', false), WhoOf(O))
    else if Cmd = 'play' then
    begin
      Result := Accept(O.Get('id', -1), true, WhoOf(O));
      if (Result = 'ok') and Companion.CanStart then
        Companion.Start(Companion.Next);
    end
    else if Cmd = 'reject' then
    begin
      Result := 'gone';
      for I := 0 to Wishes.Count - 1 do
        if TWish(Wishes[I]).ID = O.Get('id', -1) then
        begin
          TWish(Wishes[I]).Free;
          Wishes.Delete(I);
          Result := 'ok';
          Break;
        end;
    end
    else if Cmd = 'add' then
    begin
      I := O.Get('song', -1);
      if Companion.SongAt(I) = nil then
        Exit('gone');
      Companion.Run(Format('{"cmd":"add","song":%d,"first":%s%s}', [I, BoolToStr(O.Get('first', false), 'true', 'false'), WhoOf(O)]));
    end
    else if Cmd = 'start' then
    begin
      if (Companion.Next = nil) or not Companion.CanStart then
        Exit('busy');
      Companion.Start(Companion.Next);
    end
    else if Cmd = 'remove' then
      Companion.Run(Format('{"cmd":"remove","q":%d}', [O.Get('q', -1)]))
    else if Cmd = 'singers' then
      Companion.Run(Format('{"cmd":"singers","q":%d%s}', [O.Get('q', -1), WhoOf(O)]))
    else if Cmd = 'top' then
      Companion.Run(Format('{"cmd":"move","q":%d,"to":0}', [O.Get('q', -1)]))
    else if Cmd = 'pause' then
      Companion.Run(Format('{"cmd":"pause","on":%s}', [BoolToStr(O.Get('on', true), 'true', 'false')]))
    else if (Cmd = 'skip') or (Cmd = 'stop') then
      Companion.Run('{"cmd":"' + Cmd + '"}')
    else if Cmd = 'key' then
      PressKey(O.Get('key', ''))
    else
      Result := 'bad';
  finally
    Data.Free;
  end;
end;

procedure TPhone.Tick;
var
  Line, Address, ID: string;
  Role: TPhoneRole;
  Had, Active: boolean;
  Time: QWord;
  P: integer;
  R: string;
begin
  if (fServer = nil) or (Display = nil) or (Companion = nil) then
    Exit;
  Time := GetTickCount64;
  fLock.Acquire;
  try
    Active := (fSeen > 0) and (Time - fSeen < ACTIVE_MS);
  finally
    fLock.Release;
  end;
  // building the list may take a moment: never while somebody sings
  if (Active or (fLibraryVersion < 0)) and not IsSinging and ((fLibraryVersion <> Companion.Version) or Companion.Dirty) then
    BuildLibrary;

  repeat
    fLock.Acquire;
    try
      Had := fCommands.Count > 0;
      if Had then
      begin
        Line := fCommands[0];
        fCommands.Delete(0);
      end;
    finally
      fLock.Release;
    end;
    if Had then
    begin
      if Line[1] = 'h' then
        Role := prHost
      else
        Role := prGuest;
      Delete(Line, 1, 2);
      P := Pos(#9, Line);
      Address := Copy(Line, 1, P - 1);
      Delete(Line, 1, P);
      P := Pos(#9, Line);
      ID := Copy(Line, 1, P - 1);
      Delete(Line, 1, P);
      try
        R := Run(Role, Address, Line);
      except
        on E: Exception do
        begin
          Log.LogWarn('Command from a phone: ' + E.Message, 'TPhone');
          R := 'bad';
        end;
      end;
      BuildState;
      fLock.Acquire;
      try
        fResults.Values[ID] := R;
        while fResults.Count > 100 do
          fResults.Delete(0);
        Inc(fDone);
      finally
        fLock.Release;
      end;
    end;
  until not Had;

  if (Time >= fNextState) and (Active or (fState = '{}')) then
  begin
    fNextState := Time + STATE_MS;
    BuildState;
  end;
end;

end.
