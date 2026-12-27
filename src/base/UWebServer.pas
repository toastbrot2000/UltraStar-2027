// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UWebServer;

{*
 * The small web server behind the second screen (UCompanion, only this
 * computer) and the phones (UPhone, the home network).
 *
 * Threads: TWebServer is a thread of its own that accepts connections; every
 * connection then gets a thread of its own from fphttpserver, and Request runs
 * there. Request must never touch the game: it reads what the main thread has
 * prepared and leaves commands, both inside the owner's lock.
 *
 * Stop ends all connections and waits for them, so that none still runs when
 * the owner is freed. A connection that hangs gives up after SocketTimeout.
 *
 * TWebSocket stands between the network and fphttpserver: it hands over the
 * header and then only as much of the body as fphttpserver asks for, and it
 * gives up on headers that are too long or too slow.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  SyncObjs,
  ssockets,
  fphttpserver;

type
  // the connections of one server; outlives the server while any is still open
  TWebConnections = class
    private
      fLock: SyncObjs.TCriticalSection;
      fList: TList;
      fCount: integer;
    public
      constructor Create;
      destructor Destroy; override;
      procedure Add(C: TObject);
      procedure Remove(C: TObject);
      procedure EndAll;          // shuts every socket down, the threads then finish
      function Count: integer;
  end;

  TWebServer = class(TThread)
    private
      fHttp: TFPHttpServer;
      fConnections: TWebConnections;
      fOpened: TStringList;        // address=times of the last connections
      fOpenedAll: array of QWord;
      fName, fPortVariable: string;
      fFirstPort, fPorts: integer;
      procedure Serve(Sender: TObject; var Req: TFPHTTPConnectionRequest; var Res: TFPHTTPConnectionResponse);
      procedure Idle(Sender: TObject);
      procedure AllowConnect(Sender: TObject; ASocket: longint; var Allow_: boolean);
    protected
      procedure Execute; override;
      // in the connection's own thread
      procedure Request(Req: TFPHTTPConnectionRequest; Res: TFPHTTPConnectionResponse); virtual; abstract;
    public
      Port: integer;               // 0 = not ready
      Failed: boolean;             // no port could be opened
      Bind: string;                // address to listen on
      MaxBody: integer;            // larger bodies are refused before they are read, 0 = any
      // connections, checked before a connection gets its own thread; 0 = no limit
      MaxOpenEach, MaxOpenAll: integer; // in ConnectWindow
      ConnectWindow: integer;      // ms
      SocketTimeout: integer;      // ms for every read and write, 0 = the system's
      // Name for the log; tries FirstPort and the next ones, PortVariable may move them
      constructor Create(const Name, PortVariable: string; FirstPort, Ports: integer);
      destructor Destroy; override;
      // ends the connections, stops the thread and waits up to WaitMs for the connections
      procedure Stop(WaitMs: integer);
      function OpenConnections: integer;
  end;

// sends a file straight from the disk; false and 404 when it is missing or larger than MaxBytes (0 = any)
function SendFile(Res: TFPHTTPConnectionResponse; const Name: UTF8String; const Kind: string;
  const CacheControl: string = ''; MaxBytes: Int64 = 0): boolean;
// content type of a picture by its name
function KindOf(const Name: string): string;
// true if the file begins like a picture, whatever its name says
function IsPicture(const Name: UTF8String): boolean;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  WinSock2,
  {$ENDIF}
  {$IFDEF UNIX}
  BaseUnix,
  {$ENDIF}
  SysUtils,
  Math,
  Sockets,
  ULog;

const
  MAX_HEADER = 16384;           // bytes, all lines together
  HEADER_MS = 10000;            // the whole header has to be here by then
  REQUEST_MS = 30000;           // and the body too

type
  // gives fphttpserver the header alone, so that it never holds a part of the
  // body, then only as much of the body as it asks for
  TWebSocket = class(TSocketHandler)
    private
      fBuffer: array[0..4095] of byte;
      fPos, fSize: integer;     // what is left in fBuffer
      fHeader: integer;         // bytes of the header so far
      fEnd: integer;            // how much of the empty line at its end was seen, 4 = all
      fStart: QWord;
    public
      constructor Create; override;
      function Recv(const Buffer; Count: integer): integer; override;
  end;

  TWebHttp = class(TFPHttpServer)
    private
      fConnections: TWebConnections;
      fMaxBody: integer;
      procedure NewSocket(Sender: TObject; const UseSSL: boolean; out Handler: TSocketHandler);
    protected
      function CreateConnection(Data: TSocketStream): TFPHTTPConnection; override;
    public
      property Address;
  end;

  TWebConnection = class(TFPHTTPConnection)
    private
      fConnections: TWebConnections;
      fMaxBody: integer;
    protected
      procedure ReadRequestContent(ARequest: TFPHTTPConnectionRequest); override;
    public
      destructor Destroy; override;
  end;

// ---------------------------------------------------------------- connections

constructor TWebConnections.Create;
begin
  fLock := SyncObjs.TCriticalSection.Create;
  fList := TList.Create;
end;

destructor TWebConnections.Destroy;
begin
  fList.Free;
  fLock.Free;
  inherited;
end;

procedure TWebConnections.Add(C: TObject);
begin
  fLock.Acquire;
  try
    fList.Add(C);
    Inc(fCount);
  finally
    fLock.Release;
  end;
end;

procedure TWebConnections.Remove(C: TObject);
begin
  fLock.Acquire;
  try
    fList.Remove(C);
    Dec(fCount);
  finally
    fLock.Release;
  end;
end;

procedure TWebConnections.EndAll;
var
  I: integer;
begin
  fLock.Acquire;
  try
    for I := 0 to fList.Count - 1 do
      fpShutdown(TWebConnection(fList[I]).Socket.Handle, 2); // both ways
  finally
    fLock.Release;
  end;
end;

function TWebConnections.Count: integer;
begin
  fLock.Acquire;
  try
    Result := fCount;
  finally
    fLock.Release;
  end;
end;

// ---------------------------------------------------------------- reading

constructor TWebSocket.Create;
begin
  inherited;
  fStart := GetTickCount64;
end;

// -1 ends the connection
function TWebSocket.Recv(const Buffer; Count: integer): integer;
var
  Limit: QWord;
  B: byte;
begin
  Result := -1;
  if Count <= 0 then
    Exit;
  if fPos >= fSize then
  begin
    fPos := 0;
    fSize := inherited Recv(fBuffer, SizeOf(fBuffer));
    if fSize <= 0 then
    begin
      Result := fSize;
      fSize := 0;
      Exit;
    end;
  end;
  if fEnd < 4 then
    Limit := HEADER_MS
  else
    Limit := REQUEST_MS;
  if GetTickCount64 - fStart > Limit then
    Exit;

  if fEnd = 4 then
    Result := Min(Count, fSize - fPos)
  else
  begin
    Result := 0;
    while (fEnd < 4) and (Result < Count) and (fPos + Result < fSize) do
    begin
      B := fBuffer[fPos + Result];
      Inc(Result);
      if (B = 13) and not Odd(fEnd) then
        Inc(fEnd)
      else if (B = 10) and Odd(fEnd) then
        Inc(fEnd)
      else
        fEnd := Ord(B = 13);
    end;
    Inc(fHeader, Result);
    if fHeader > MAX_HEADER then
      Exit(-1);
  end;
  Move(fBuffer[fPos], PByte(@Buffer)^, Result);
  Inc(fPos, Result);
end;

procedure TWebHttp.NewSocket(Sender: TObject; const UseSSL: boolean; out Handler: TSocketHandler);
begin
  Handler := TWebSocket.Create;
end;

function TWebHttp.CreateConnection(Data: TSocketStream): TFPHTTPConnection;
var
  C: TWebConnection;
begin
  C := TWebConnection.Create(Self, Data);
  C.fConnections := fConnections;
  C.fMaxBody := fMaxBody;
  fConnections.Add(C);
  Result := C;
end;

procedure TWebConnection.ReadRequestContent(ARequest: TFPHTTPConnectionRequest);
begin
  if (fMaxBody > 0) and ((ARequest.ContentLength < 0) or (ARequest.ContentLength > fMaxBody)) then
    raise Exception.Create('request too large');
  inherited;
end;

destructor TWebConnection.Destroy;
begin
  fConnections.Remove(Self);
  inherited;
end;

// ---------------------------------------------------------------- server

constructor TWebServer.Create(const Name, PortVariable: string; FirstPort, Ports: integer);
begin
  inherited Create(true);
  fName := Name;
  fPortVariable := PortVariable;
  fFirstPort := FirstPort;
  fPorts := Ports;
  fConnections := TWebConnections.Create;
  fOpened := TStringList.Create;
end;

destructor TWebServer.Destroy;
begin
  fOpened.Free;
  // a connection that did not give up in time still uses the list: it stays
  if fConnections.Count = 0 then
    fConnections.Free;
  inherited;
end;

function TWebServer.OpenConnections: integer;
begin
  Result := fConnections.Count;
end;

procedure TWebServer.Stop(WaitMs: integer);
var
  Until_: QWord;
begin
  fConnections.EndAll;
  Terminate;
  WaitFor;
  fConnections.EndAll; // any that came in meanwhile
  Until_ := GetTickCount64 + QWord(WaitMs);
  while (fConnections.Count > 0) and (GetTickCount64 < Until_) do
    Sleep(20);
end;

procedure TWebServer.Idle(Sender: TObject);
begin
  Port := fHttp.Port;
  if Terminated then
    fHttp.Active := false;
end;

procedure TWebServer.Serve(Sender: TObject; var Req: TFPHTTPConnectionRequest; var Res: TFPHTTPConnectionResponse);
var
  H: TFPHttpServer;
begin
  // a page that was still open may ask before the first idle moment
  H := fHttp;
  if (Port = 0) and Assigned(H) then
    Port := H.Port;
  Request(Req, Res);
end;

// before a connection gets its own thread: not too many, and none that hangs
procedure TWebServer.AllowConnect(Sender: TObject; ASocket: longint; var Allow_: boolean);
var
  Peer: TInetSockAddr;
  Len: TSockLen;
  Who, Times: string;
  Now_, T: QWord;
  I, Count, P: integer;
  {$IFDEF MSWINDOWS}
  Timeout: DWord;           // Windows takes milliseconds
  {$ELSE}
  Timeout: TTimeVal;        // the others a time value
  {$ENDIF}
begin
  Allow_ := false;
  Now_ := GetTickCount64;
  if (MaxOpenEach > 0) or (MaxOpenAll > 0) then
  begin
    Len := SizeOf(Peer);
    FillChar(Peer, SizeOf(Peer), 0);
    if fpGetPeerName(ASocket, @Peer, @Len) <> 0 then
      Exit;
    Who := NetAddrToStr(Peer.sin_addr);
    // all of them together
    Count := 0;
    for I := 0 to High(fOpenedAll) do
      if Now_ - fOpenedAll[I] < QWord(ConnectWindow) then
        Inc(Count);
    if (MaxOpenAll > 0) and (Count >= MaxOpenAll) then
      Exit;
    // each address
    if fOpened.Count > 500 then
      fOpened.Clear;
    Times := fOpened.Values[Who];
    Count := 0;
    I := 1;
    while I <= Length(Times) do
    begin
      P := I;
      while (I <= Length(Times)) and (Times[I] <> ',') do
        Inc(I);
      T := StrToQWordDef(Copy(Times, P, I - P), 0);
      if Now_ - T < QWord(ConnectWindow) then
        Inc(Count);
      Inc(I);
    end;
    if (MaxOpenEach > 0) and (Count >= MaxOpenEach) then
      Exit;
    // keep only the recent ones
    if Length(Times) > 1000 then
      Times := Copy(Times, Length(Times) - 500, 600);
    fOpened.Values[Who] := Times + ',' + IntToStr(Now_);
    SetLength(fOpenedAll, Length(fOpenedAll) + 1);
    fOpenedAll[High(fOpenedAll)] := Now_;
    if Length(fOpenedAll) > 4 * MaxOpenAll then
      fOpenedAll := Copy(fOpenedAll, Length(fOpenedAll) - MaxOpenAll, MaxOpenAll);
  end;
  if SocketTimeout > 0 then
  begin
    {$IFDEF MSWINDOWS}
    Timeout := SocketTimeout;
    {$ELSE}
    Timeout.tv_sec := SocketTimeout div 1000;
    Timeout.tv_usec := (SocketTimeout mod 1000) * 1000;
    {$ENDIF}
    fpSetSockOpt(ASocket, SOL_SOCKET, SO_RCVTIMEO, @Timeout, SizeOf(Timeout));
    fpSetSockOpt(ASocket, SOL_SOCKET, SO_SNDTIMEO, @Timeout, SizeOf(Timeout));
  end;
  Allow_ := true;
end;

procedure TWebServer.Execute;
var
  I, First: integer;
  H: TWebHttp;
begin
  First := StrToIntDef(SysUtils.GetEnvironmentVariable(fPortVariable), fFirstPort);
  for I := 0 to fPorts - 1 do
  begin
    if Terminated then
      Exit;
    H := TWebHttp.Create(nil);
    H.fConnections := fConnections;
    H.fMaxBody := MaxBody;
    fHttp := H;
    try
      try
        H.Address := Bind;
        H.Port := First + I;
        H.Threaded := true;
        H.AcceptIdleTimeout := 100;
        H.OnAcceptIdle := Idle;
        H.OnRequest := Serve;
        H.OnGetSocketHandler := H.NewSocket;
        if (MaxOpenEach > 0) or (MaxOpenAll > 0) or (SocketTimeout > 0) then
          H.OnAllowConnect := AllowConnect;
        H.Active := true; // returns when the server is stopped
        Exit;
      except
        on E: Exception do
          Log.LogInfo(Format('Port %d: %s', [First + I, E.Message]), fName);
      end;
    finally
      fHttp := nil;
      H.Free;
    end;
  end;
  Failed := true;
end;

// ---------------------------------------------------------------- answers

function SendFile(Res: TFPHTTPConnectionResponse; const Name: UTF8String; const Kind: string;
  const CacheControl: string; MaxBytes: Int64): boolean;
var
  Handle: THandle;
  Data: THandleStream;
begin
  Result := false;
  Handle := THandle(-1);
  if Name <> '' then
    Handle := FileOpen(UTF8Decode(Name), fmOpenRead or fmShareDenyNone);
  if Handle = THandle(-1) then
  begin
    Res.Code := 404;
    Exit;
  end;
  // straight from the file, nothing is kept in memory
  Data := THandleStream.Create(Handle);
  try
    if (MaxBytes > 0) and (Data.Size > MaxBytes) then
    begin
      Res.Code := 404;
      Exit;
    end;
    Res.ContentType := Kind;
    if CacheControl <> '' then
      Res.SetCustomHeader('Cache-Control', CacheControl);
    Res.ContentLength := Data.Size;
    Res.ContentStream := Data;
    Res.SendContent;
    Res.ContentStream := nil;
    Result := true;
  finally
    Data.Free;
    FileClose(Handle);
  end;
end;

function KindOf(const Name: string): string;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(Name));
  if Ext = '.png' then Result := 'image/png'
  else if Ext = '.webp' then Result := 'image/webp'
  else if Ext = '.gif' then Result := 'image/gif'
  else if Ext = '.bmp' then Result := 'image/bmp'
  else Result := 'image/jpeg';
end;

function IsPicture(const Name: UTF8String): boolean;
var
  Handle: THandle;
  Head: string[12];
begin
  Result := false;
  Handle := FileOpen(UTF8Decode(Name), fmOpenRead or fmShareDenyNone);
  if Handle = THandle(-1) then
    Exit;
  try
    SetLength(Head, 12);
    if FileRead(Handle, Head[1], 12) < 12 then
      Exit;
  finally
    FileClose(Handle);
  end;
  Result := (Copy(Head, 1, 3) = #$FF#$D8#$FF) or (Copy(Head, 1, 4) = #$89'PNG') or
    (Copy(Head, 1, 4) = 'GIF8') or (Copy(Head, 1, 2) = 'BM') or
    ((Copy(Head, 1, 4) = 'RIFF') and (Copy(Head, 9, 4) = 'WEBP'));
end;

end.
