// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UWebClient;

{*
 * Questions to the internet: the update check (UUpdate) and the phones' relay
 * (UPhone). On Windows through WinHTTP, which brings the system's proxy and
 * certificates; elsewhere through fphttpclient.
 *
 * What may be asked is up to the callers: the update check only goes to
 * GitHub over https and checks the setup's digest, the relay only to the
 * address in config.ini. This unit only carries the question and the answer.
 *
 * Threads: one question at a time per client, in the caller's thread. Cancel
 * may come from any other thread; it ends a question that waits and every
 * later one.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  SyncObjs;

type
  // after every piece of the answer; false stops the question
  TWebProgress = function(Done, Total: int64): boolean of object;

  TWebTimeouts = record
    Resolve, Connect, Send, Receive: integer; // ms
  end;

  TWebClient = class
    private
      fLock: SyncObjs.TCriticalSection;
      fAgent: string;
      fAutoProxy: boolean;
      fCancelled: boolean;
      fSession: Pointer;   // WinHTTP
      fRequest: Pointer;   // the question on its way, Cancel closes it
      fClient: TObject;    // TFPHTTPClient elsewhere
    public
      // AutoProxy: also look for a proxy script, as the browser does
      constructor Create(const Agent: string; AutoProxy: boolean);
      destructor Destroy; override;
      // the answer goes to Dest, at most Limit bytes; Status is the HTTP code, 0 = no answer;
      // true when the whole answer arrived, whatever its code
      function Ask(const Method, Host: string; Port: integer; Secure: boolean; const Path, Headers: string;
        const Body: RawByteString; const Timeouts: TWebTimeouts; Dest: TStream; Limit: int64;
        out Status: integer; Progress: TWebProgress = nil): boolean;
      procedure Cancel;
      function Cancelled: boolean;
  end;

function Timeouts(Resolve, Connect, Send, Receive: integer): TWebTimeouts;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  {$ELSE}
  fphttpclient,
  opensslsockets,
  {$ENDIF}
  SysUtils;

{$IFDEF MSWINDOWS}
type
  HINTERNET = Pointer;

function WinHttpOpen(pszAgent: PWideChar; dwAccessType: DWORD; pszProxy, pszProxyBypass: PWideChar; dwFlags: DWORD): HINTERNET; stdcall; external 'winhttp.dll';
function WinHttpConnect(hSession: HINTERNET; pswzServerName: PWideChar; nServerPort: Word; dwReserved: DWORD): HINTERNET; stdcall; external 'winhttp.dll';
function WinHttpOpenRequest(hConnect: HINTERNET; pwszVerb, pwszObjectName, pwszVersion, pwszReferrer: PWideChar; ppwszAcceptTypes: Pointer; dwFlags: DWORD): HINTERNET; stdcall; external 'winhttp.dll';
function WinHttpSendRequest(hRequest: HINTERNET; lpszHeaders: PWideChar; dwHeadersLength: DWORD; lpOptional: Pointer; dwOptionalLength, dwTotalLength: DWORD; dwContext: PtrUInt): BOOL; stdcall; external 'winhttp.dll';
function WinHttpReceiveResponse(hRequest: HINTERNET; lpReserved: Pointer): BOOL; stdcall; external 'winhttp.dll';
function WinHttpQueryHeaders(hRequest: HINTERNET; dwInfoLevel: DWORD; pwszName: PWideChar; lpBuffer: Pointer; var lpdwBufferLength: DWORD; lpdwIndex: PDWORD): BOOL; stdcall; external 'winhttp.dll';
function WinHttpReadData(hRequest: HINTERNET; lpBuffer: Pointer; dwNumberOfBytesToRead: DWORD; var lpdwNumberOfBytesRead: DWORD): BOOL; stdcall; external 'winhttp.dll';
function WinHttpSetTimeouts(hInternet: HINTERNET; nResolveTimeout, nConnectTimeout, nSendTimeout, nReceiveTimeout: Integer): BOOL; stdcall; external 'winhttp.dll';
function WinHttpCloseHandle(hInternet: HINTERNET): BOOL; stdcall; external 'winhttp.dll';

const
  WINHTTP_ACCESS_TYPE_DEFAULT_PROXY = 0;
  WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY = 4;
  WINHTTP_FLAG_SECURE = $00800000;
  WINHTTP_QUERY_CONTENT_LENGTH = 5;
  WINHTTP_QUERY_STATUS_CODE = 19;
  WINHTTP_QUERY_FLAG_NUMBER = $20000000;
{$ENDIF}

function Timeouts(Resolve, Connect, Send, Receive: integer): TWebTimeouts;
begin
  Result.Resolve := Resolve;
  Result.Connect := Connect;
  Result.Send := Send;
  Result.Receive := Receive;
end;

constructor TWebClient.Create(const Agent: string; AutoProxy: boolean);
begin
  fLock := SyncObjs.TCriticalSection.Create;
  fAgent := Agent;
  fAutoProxy := AutoProxy;
end;

destructor TWebClient.Destroy;
begin
  Cancel;
  fLock.Free;
  inherited;
end;

function TWebClient.Cancelled: boolean;
begin
  fLock.Acquire;
  try
    Result := fCancelled;
  finally
    fLock.Release;
  end;
end;

procedure TWebClient.Cancel;
begin
  fLock.Acquire;
  try
    fCancelled := true;
    {$IFDEF MSWINDOWS}
    if Assigned(fRequest) then
      WinHttpCloseHandle(fRequest);
    fRequest := nil;
    if Assigned(fSession) then
      WinHttpCloseHandle(fSession);
    fSession := nil;
    {$ELSE}
    if Assigned(fClient) then
      TFPHTTPClient(fClient).Terminate;
    {$ENDIF}
  finally
    fLock.Release;
  end;
end;

{$IFDEF MSWINDOWS}
function TWebClient.Ask(const Method, Host: string; Port: integer; Secure: boolean; const Path, Headers: string;
  const Body: RawByteString; const Timeouts: TWebTimeouts; Dest: TStream; Limit: int64;
  out Status: integer; Progress: TWebProgress): boolean;
var
  Connection, Request: HINTERNET;
  Flags, Size, Got, Code, Total: DWORD;
  Buffer: array[0..65535] of byte;
  Access: DWORD;
  Extra: UnicodeString;
  Done: int64;
begin
  Result := false;
  Status := 0;
  fLock.Acquire;
  try
    if fCancelled then
      Exit;
    if fSession = nil then
    begin
      Access := WINHTTP_ACCESS_TYPE_DEFAULT_PROXY;
      if fAutoProxy then
        Access := WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY;
      fSession := WinHttpOpen(PWideChar(UnicodeString(fAgent)), Access, nil, nil, 0);
      if fSession = nil then
        Exit;
    end;
    Connection := WinHttpConnect(fSession, PWideChar(UnicodeString(Host)), Port, 0);
  finally
    fLock.Release;
  end;
  if Connection = nil then
    Exit;
  try
    Flags := 0;
    if Secure then
      Flags := WINHTTP_FLAG_SECURE;
    Request := WinHttpOpenRequest(Connection, PWideChar(UnicodeString(Method)), PWideChar(UnicodeString(Path)), nil, nil, nil, Flags);
    if Request = nil then
      Exit;
    fLock.Acquire;
    if fCancelled then
    begin
      fLock.Release;
      WinHttpCloseHandle(Request);
      Exit;
    end;
    fRequest := Request;
    fLock.Release;
    try
      WinHttpSetTimeouts(Request, Timeouts.Resolve, Timeouts.Connect, Timeouts.Send, Timeouts.Receive);
      Extra := UnicodeString(Headers);
      if Extra = '' then
      begin
        if not WinHttpSendRequest(Request, nil, 0, PAnsiChar(Body), Length(Body), Length(Body), 0) then
          Exit;
      end
      else if not WinHttpSendRequest(Request, PWideChar(Extra), DWORD(-1), PAnsiChar(Body), Length(Body), Length(Body), 0) then
        Exit;
      if not WinHttpReceiveResponse(Request, nil) then
        Exit;
      Code := 0;
      Size := SizeOf(Code);
      if WinHttpQueryHeaders(Request, WINHTTP_QUERY_STATUS_CODE or WINHTTP_QUERY_FLAG_NUMBER, nil, @Code, Size, nil) then
        Status := Code;
      Total := 0;
      Size := SizeOf(Total);
      WinHttpQueryHeaders(Request, WINHTTP_QUERY_CONTENT_LENGTH or WINHTTP_QUERY_FLAG_NUMBER, nil, @Total, Size, nil);
      Done := 0;
      repeat
        Got := 0;
        if not WinHttpReadData(Request, @Buffer[0], SizeOf(Buffer), Got) then
          Exit;
        if Done + Got > Limit then
          Exit;
        if Got > 0 then
          Dest.WriteBuffer(Buffer[0], Got);
        Inc(Done, Got);
        if Assigned(Progress) and not Progress(Done, Total) then
          Exit;
      until Got = 0;
      Result := (Total = 0) or (Done = Total);
    finally
      // Cancel may have closed it already
      fLock.Acquire;
      if fRequest = Request then
      begin
        WinHttpCloseHandle(Request);
        fRequest := nil;
      end;
      fLock.Release;
    end;
  finally
    WinHttpCloseHandle(Connection);
  end;
end;
{$ELSE}
function TWebClient.Ask(const Method, Host: string; Port: integer; Secure: boolean; const Path, Headers: string;
  const Body: RawByteString; const Timeouts: TWebTimeouts; Dest: TStream; Limit: int64;
  out Status: integer; Progress: TWebProgress): boolean;
var
  Client: TFPHTTPClient;
  Answer: TMemoryStream;
  Lines: TStringList;
  Scheme: string;
  I: integer;
begin
  Result := false;
  Status := 0;
  Client := TFPHTTPClient.Create(nil);
  Answer := TMemoryStream.Create;
  Lines := TStringList.Create;
  try
    fLock.Acquire;
    try
      if fCancelled then
        Exit;
      fClient := Client;
    finally
      fLock.Release;
    end;
    Client.IOTimeout := Timeouts.Receive;
    Client.ConnectTimeout := Timeouts.Connect;
    Lines.Text := Headers;
    for I := 0 to Lines.Count - 1 do
      if Pos(':', Lines[I]) > 0 then
        Client.AddHeader(Trim(Copy(Lines[I], 1, Pos(':', Lines[I]) - 1)), Trim(Copy(Lines[I], Pos(':', Lines[I]) + 1, MaxInt)));
    if Body <> '' then
      Client.RequestBody := TRawByteStringStream.Create(Body);
    Scheme := 'http://';
    if Secure then
      Scheme := 'https://';
    try
      Client.HTTPMethod(Method, Format('%s%s:%d%s', [Scheme, Host, Port, Path]), Answer, []);
      Status := Client.ResponseStatusCode;
      if Answer.Size <= Limit then
      begin
        Answer.Position := 0;
        Dest.CopyFrom(Answer, Answer.Size);
        Result := not Assigned(Progress) or Progress(Answer.Size, Answer.Size);
      end;
    except
      Status := 0;
    end;
  finally
    fLock.Acquire;
    fClient := nil;
    fLock.Release;
    Client.RequestBody.Free;
    Client.Free;
    Answer.Free;
    Lines.Free;
  end;
end;
{$ENDIF}

end.
