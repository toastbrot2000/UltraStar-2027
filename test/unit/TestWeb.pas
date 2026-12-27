// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestWeb;

// The shared web server and web client, against each other on this computer.

{$MODE Delphi}

interface

uses
  fpcunit,
  testregistry,
  Classes,
  SysUtils,
  fphttpserver,
  UWebClient,
  UWebServer;

type
  TTestServer = class(TWebServer)
    protected
      procedure Request(Req: TFPHTTPConnectionRequest; Res: TFPHTTPConnectionResponse); override;
  end;

  TWebTest = class(TTestCase)
    private
      fServer: TTestServer;
      fStopAfter: int64;
      function Get(const Path: string; Limit: int64; out Status: integer; out Body: RawByteString;
        Progress: TWebProgress = nil; const Method: string = 'GET'; const Data: RawByteString = ''): boolean;
      function Raw(const Parts: array of RawByteString): RawByteString;
      function StopEarly(Done, Total: int64): boolean;
    protected
      procedure SetUp; override;
      procedure TearDown; override;
    published
      procedure AnswersArrive;
      procedure OtherCodes;
      procedure LargeAnswersAreRefused;
      procedure ProgressMayStop;
      procedure CancelledClientsAskNothing;
      procedure LargeBodiesAreRefused;
      procedure LongerBodiesThanSaid;
      procedure RequestsInPieces;
      procedure EndlessHeaders;
      procedure FilesAndTypes;
      procedure PicturesByContent;
      procedure StopEndsOpenConnections;
      procedure ConnectionLimits;
      procedure UpdateCheckRules;
      procedure UpdateDigest;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  {$ENDIF}
  ssockets,
  UUpdate;

const
  PORT = 8291;

procedure TTestServer.Request(Req: TFPHTTPConnectionRequest; Res: TFPHTTPConnectionResponse);
begin
  if Req.URL = '/hello' then
    Res.Content := 'hello'
  else if Req.URL = '/big' then
    Res.Content := StringOfChar('x', 200000)
  else if Req.URL = '/echo' then
    Res.Content := Req.Method + ':' + Req.GetCustomHeader('X-Test') + ':' + Req.Content
  else if Req.URL = '/file' then
    SendFile(Res, ParamStr(0), KindOf('a.png'), 'max-age=5', 0)
  else if Req.URL = '/smallfile' then
    SendFile(Res, ParamStr(0), KindOf('a.png'), '', 10)
  else
    Res.Code := 404;
end;

procedure TWebTest.SetUp;
var
  Until_: QWord;
begin
  fServer := TTestServer.Create('TWebTest', 'USDX_TESTWEB_PORT', PORT, 5);
  fServer.Bind := '127.0.0.1';
  fServer.MaxBody := 100;
  fServer.SocketTimeout := 3000;
  fServer.Start;
  Until_ := GetTickCount64 + 5000;
  while (fServer.Port = 0) and not fServer.Failed and (GetTickCount64 < Until_) do
    Sleep(20);
  AssertTrue('the server runs', fServer.Port > 0);
end;

procedure TWebTest.TearDown;
begin
  fServer.Stop(2000);
  FreeAndNil(fServer);
end;

function TWebTest.Get(const Path: string; Limit: int64; out Status: integer; out Body: RawByteString;
  Progress: TWebProgress; const Method: string; const Data: RawByteString): boolean;
var
  C: TWebClient;
  M: TMemoryStream;
begin
  C := TWebClient.Create('test', false);
  M := TMemoryStream.Create;
  try
    Result := C.Ask(Method, '127.0.0.1', fServer.Port, false, Path, 'X-Test: yes'#13#10, Data,
      Timeouts(2000, 2000, 2000, 2000), M, Limit, Status, Progress);
    SetString(Body, PAnsiChar(M.Memory), M.Size);
  finally
    M.Free;
    C.Free;
  end;
end;

function TWebTest.StopEarly(Done, Total: int64): boolean;
begin
  Result := Done < fStopAfter;
end;

procedure TWebTest.AnswersArrive;
var
  S: integer;
  B: RawByteString;
begin
  AssertTrue(Get('/hello', 1000, S, B));
  AssertEquals(200, S);
  AssertEquals('hello', Trim(B)); // the server's text ends with a line break
  AssertTrue(Get('/echo', 1000, S, B, nil, 'POST', 'body'));
  AssertEquals('headers and body arrive', 'POST:yes:body', Trim(B));
end;

procedure TWebTest.OtherCodes;
var
  S: integer;
  B: RawByteString;
begin
  AssertTrue('a whole answer, whatever its code', Get('/nothing', 1000, S, B));
  AssertEquals(404, S);
end;

procedure TWebTest.LargeAnswersAreRefused;
var
  S: integer;
  B: RawByteString;
begin
  AssertFalse(Get('/big', 1000, S, B));
  AssertTrue('just fits', Get('/big', 200002, S, B));
  AssertEquals(200000, Length(Trim(B)));
end;

procedure TWebTest.ProgressMayStop;
var
  S: integer;
  B: RawByteString;
begin
  fStopAfter := 1;
  AssertFalse(Get('/big', 300000, S, B, StopEarly));
  fStopAfter := MaxInt;
  AssertTrue(Get('/big', 300000, S, B, StopEarly));
end;

procedure TWebTest.CancelledClientsAskNothing;
var
  C: TWebClient;
  M: TMemoryStream;
  S: integer;
begin
  C := TWebClient.Create('test', false);
  M := TMemoryStream.Create;
  try
    C.Cancel;
    AssertTrue(C.Cancelled);
    AssertFalse(C.Ask('GET', '127.0.0.1', fServer.Port, false, '/hello', '', '', Timeouts(2000, 2000, 2000, 2000), M, 1000, S));
    AssertEquals(0, S);
    AssertEquals(0, M.Size);
  finally
    M.Free;
    C.Free;
  end;
end;

procedure TWebTest.LargeBodiesAreRefused;
var
  S: integer;
  B: RawByteString;
begin
  Get('/echo', 1000, S, B, nil, 'POST', StringOfChar('y', 101));
  AssertTrue('no answer for a body over the limit', S <> 200);
  AssertTrue(Get('/echo', 1000, S, B, nil, 'POST', StringOfChar('y', 100)));
  AssertEquals(200, S);
end;

// sends the parts one after the other and returns the whole answer
function TWebTest.Raw(const Parts: array of RawByteString): RawByteString;
var
  S: TInetSocket;
  I, N: integer;
  Buffer: array[0..1023] of AnsiChar;
  Piece: RawByteString;
begin
  Result := '';
  S := TInetSocket.Create('127.0.0.1', fServer.Port);
  try
    S.IOTimeout := 4000;
    for I := 0 to High(Parts) do
    begin
      if I > 0 then
        Sleep(50);
      if S.Write(Parts[I][1], Length(Parts[I])) <= 0 then
        Break;
    end;
    repeat
      N := S.Read(Buffer, SizeOf(Buffer));
      if N > 0 then
      begin
        SetString(Piece, PAnsiChar(@Buffer), N);
        Result := Result + Piece;
      end;
    until N <= 0;
  finally
    S.Free;
  end;
end;

// more was written into the memory than there was room for
procedure TWebTest.LongerBodiesThanSaid;
var
  I, S: integer;
  B: RawByteString;
begin
  for I := 1 to 50 do
    Raw(['POST /echo HTTP/1.1'#13#10'Host: x'#13#10'Content-Length: 1'#13#10#13#10 + StringOfChar('A', 3900)]);
  AssertTrue('still there', Get('/hello', 1000, S, B));
  AssertEquals('hello', Trim(B));
end;

procedure TWebTest.RequestsInPieces;
const
  HEAD = 'POST /echo HTTP/1.1'#13#10'Host: x'#13#10'Content-Length: 5'#13#10;
begin
  AssertTrue('in one', Pos('POST::abcde', Raw([HEAD + #13#10'abcde'])) > 0);
  AssertTrue('body later', Pos('POST::abcde', Raw([HEAD + #13#10, 'ab', 'cde'])) > 0);
  AssertTrue('cut in the empty line', Pos('POST::abcde', Raw([HEAD + #13, #10'ab', 'cde'])) > 0);
  AssertTrue('cut before it', Pos('POST::abcde', Raw([Copy(HEAD, 1, Length(HEAD) - 1), #10#13#10'abcde'])) > 0);
end;

procedure TWebTest.EndlessHeaders;
var
  S: integer;
  B: RawByteString;
begin
  AssertEquals('no answer', 0, Pos('200', Raw(['GET /hello HTTP/1.1'#13#10'X: ' + StringOfChar('a', 20000) + #13#10#13#10])));
  AssertTrue(Get('/hello', 1000, S, B));
end;

procedure TWebTest.PicturesByContent;
var
  Name: string;
  F: TFileStream;

  procedure Put(const S: RawByteString);
  begin
    F := TFileStream.Create(Name, fmCreate);
    try
      F.Write(S[1], Length(S));
    finally
      F.Free;
    end;
  end;

begin
  Name := SysUtils.GetTempFileName;
  try
    Put(#$FF#$D8#$FF#$E0'0123456789');
    AssertTrue('a JPEG', IsPicture(Name));
    Put(#$89'PNG'#13#10#26#10'0123456789');
    AssertTrue('a PNG', IsPicture(Name));
    Put('[Game]'#10'Players=1'#10);
    AssertFalse('settings', IsPicture(Name));
    Put('BM');
    AssertFalse('too short', IsPicture(Name));
  finally
    SysUtils.DeleteFile(Name);
  end;
  AssertFalse('missing', IsPicture(Name));
end;

procedure TWebTest.FilesAndTypes;
var
  S: integer;
  B: RawByteString;
begin
  AssertTrue(Get('/file', 100000000, S, B));
  AssertEquals(200, S);
  AssertTrue(Length(B) > 1000);
  AssertEquals('too large for the limit', True, Get('/smallfile', 1000, S, B));
  AssertEquals(404, S);
  AssertEquals('image/png', KindOf('A.PNG'));
  AssertEquals('image/webp', KindOf('x.webp'));
  AssertEquals('image/jpeg', KindOf('x.jpg'));
  AssertEquals('image/jpeg', KindOf('x'));
end;

procedure TWebTest.StopEndsOpenConnections;
var
  Idle: TInetSocket;
  Start: QWord;
begin
  Idle := TInetSocket.Create('127.0.0.1', fServer.Port);
  try
    Sleep(200);
    AssertEquals(1, fServer.OpenConnections);
    Start := GetTickCount64;
    fServer.Stop(5000);
    AssertTrue('quick', GetTickCount64 - Start < 2500);
    AssertEquals(0, fServer.OpenConnections);
  finally
    Idle.Free;
  end;
end;

// a second server that takes only two connections of an address in its window
procedure TWebTest.ConnectionLimits;
var
  Small: TTestServer;
  A, B, C: TInetSocket;
  Until_: QWord;
  Status: integer;
  Body: RawByteString;
begin
  Small := TTestServer.Create('TWebTest', 'USDX_TESTWEB_PORT2', PORT + 10, 5);
  A := nil;
  B := nil;
  C := nil;
  try
    Small.Bind := '127.0.0.1';
    Small.MaxOpenEach := 2;
    Small.MaxOpenAll := 10;
    Small.ConnectWindow := 60000;
    Small.SocketTimeout := 2000;
    Small.Start;
    Until_ := GetTickCount64 + 5000;
    while (Small.Port = 0) and not Small.Failed and (GetTickCount64 < Until_) do
      Sleep(20);
    A := TInetSocket.Create('127.0.0.1', Small.Port);
    B := TInetSocket.Create('127.0.0.1', Small.Port);
    Sleep(300);
    AssertEquals('two are let in', 2, Small.OpenConnections);
    C := TInetSocket.Create('127.0.0.1', Small.Port);
    Sleep(300);
    AssertEquals('the third is closed at once', 2, Small.OpenConnections);
  finally
    C.Free;
    B.Free;
    A.Free;
    Small.Stop(3000);
    Small.Free;
  end;
  // the first server has no limits
  AssertTrue(Get('/hello', 1000, Status, Body));
end;

procedure SetTestServer(const Value: string);
begin
  {$IFDEF MSWINDOWS}
  if Value = '' then
    SetEnvironmentVariableW('USDX_UPDATE_TEST', nil)
  else
    SetEnvironmentVariableW('USDX_UPDATE_TEST', PWideChar(UnicodeString(Value)));
  {$ENDIF}
end;

procedure TWebTest.UpdateCheckRules;
var
  M: TMemoryStream;
  Base: string;
begin
  {$IFNDEF MSWINDOWS}
  Exit; // no installer, no update check
  {$ENDIF}
  Base := Format('http://127.0.0.1:%d', [fServer.Port]);
  M := TMemoryStream.Create;
  try
    SetTestServer('');
    AssertFalse('plain http only for the stand-in', UpdateGet(Base + '/hello', M, 1000, nil));
    SetTestServer(Base);
    M.Clear;
    AssertTrue('the stand-in', UpdateGet(Base + '/hello', M, 1000, nil));
    AssertTrue(M.Size >= 5);
    M.Clear;
    AssertFalse('only 200 counts', UpdateGet(Base + '/nothing', M, 1000, nil));
    M.Clear;
    AssertFalse('limit', UpdateGet(Base + '/big', M, 1000, nil));
    AssertFalse('another name for this computer', UpdateGet(Format('http://localhost:%d/hello', [fServer.Port]), M, 1000, nil));
    AssertFalse('other schemes', UpdateGet(Format('ftp://127.0.0.1:%d/hello', [fServer.Port]), M, 1000, nil));
    AssertFalse('no path', UpdateGet('https://example.invalid', M, 1000, nil));
    AssertFalse('bad port', UpdateGet('https://example.invalid:99999/x', M, 1000, nil));
  finally
    SetTestServer('');
    M.Free;
  end;
end;

procedure TWebTest.UpdateDigest;
var
  M: TMemoryStream;
  S: AnsiString;
begin
  {$IFNDEF MSWINDOWS}
  Exit;
  {$ENDIF}
  M := TMemoryStream.Create;
  try
    S := 'abc';
    M.WriteBuffer(S[1], 3);
    AssertEquals('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', Sha256Of(M));
  finally
    M.Free;
  end;
end;

initialization
  RegisterTest(TWebTest);
end.
