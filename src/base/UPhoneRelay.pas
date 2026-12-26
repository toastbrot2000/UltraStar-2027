// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UPhoneRelay;

{*
 * The way through the internet, for phones outside the home network. An own
 * relay (relay/ in the source) passes the phones' questions on: the game asks
 * it for them, answers them with TPhone.Answer like the ones from the home
 * network and sends the answers back with its next question. The game only
 * connects outwards, nothing in the home network is opened.
 *
 * The relay knows the game by a password from config.ini. The phones only get
 * the number of a room, new whenever the game starts, and the keys as before.
 *}

{*
 * Threads: TPhoneRelay is a thread of its own. It calls Answer and Room in
 * that thread, so both must lock what they share with the game. Stop may come
 * from any thread and also ends a question that waits for the relay.
 *
 * The protocol, see relay/README.md: POST /game/open gives a room,
 * POST /game/<room>/next hands in the answers of the last round and the
 * guests' key, and waits for new questions; a relay that knows short codes
 * answers with the code for that key too.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  fpjson,
  UPhoneAccess,
  UWebClient;

type
  TPhoneAnswerFunc = function(const C: TCall): TAnswer of object;
  TPhoneRoomEvent = procedure(const Room: string) of object;
  TPhoneKeyFunc = function: string of object;

  TPhoneRelay = class(TThread)
    private
      fAnswer: TPhoneAnswerFunc;
      fOnRoom: TPhoneRoomEvent;
      fGuest: TPhoneKeyFunc;
      fOnCode: TPhoneRoomEvent;
      fCode: string;           // the short code the TV shows last
      fSecure: boolean;
      fHost: string;
      fPort: integer;
      fPrefix: string;         // path of the relay on its server, without '/' at the end
      fToken: string;
      fProblem: string;        // last thing that went wrong, logged once
      fClient: TWebClient;     // Stop cancels the question on its way
      function Post(const Path: string; const Body: RawByteString; Seconds: integer; out Code: integer): RawByteString;
      procedure Problem(const What: string);
      procedure Pause(Ms: integer);
      function Handle(Calls: TJSONArray): RawByteString;
      procedure SetCode(const Code: string);
      procedure CloseRoom(const Room: string);
    protected
      procedure Execute; override;
    public
      // Answer is called for every question of a phone, Room when the room changes ('' = none),
      // Guest for the guests' key and Code when the short code changes ('' = none); all in this thread
      constructor Create(Answer: TPhoneAnswerFunc; Room: TPhoneRoomEvent; Guest: TPhoneKeyFunc; Code: TPhoneRoomEvent; const Url, Token: string);
      destructor Destroy; override;
      procedure Stop;          // also ends a question that is waiting
  end;

// https://host[:port][/path] of the relay; plain http only on this computer, for tests
function SplitRelayUrl(const Url: string; out Secure: boolean; out Host: string; out Port: integer; out Prefix: string): boolean;
// a short code as the relay may send it, '' for anything else
function OnlyRoomCode(const S: string): string;

implementation

uses
  Math,
  SysUtils,
  jsonparser,
  base64,
  ULog;

const
  RELAY_WAIT_S = 30;      // the relay holds a question up to 20 seconds
  RELAY_RETRY_MS = 10000;
  RELAY_ROOM_CHARS = 16;
  RELAY_ROUND_BYTES = 3 * 1024 * 1024; // answers of one round; the rest are asked again
  CODE_SIGNS = 'CDFHJKMNPRTVWX23456789';  // as in relay/worker.js
  CODE_MIN = 4;
  CODE_MAX = 8;

function OnlyRoomCode(const S: string): string;
var
  I: integer;
begin
  Result := '';
  if (Length(S) < CODE_MIN) or (Length(S) > CODE_MAX) then
    Exit;
  for I := 1 to Length(S) do
    if Pos(S[I], CODE_SIGNS) = 0 then
      Exit;
  Result := S;
end;

// https://host[:port][/path]; plain http only on this computer, for tests
function SplitRelayUrl(const Url: string; out Secure: boolean; out Host: string; out Port: integer; out Prefix: string): boolean;
var
  Rest: string;
  I: integer;
begin
  Result := false;
  Rest := Trim(Url);
  if LowerCase(Copy(Rest, 1, 8)) = 'https://' then
  begin
    Secure := true;
    Delete(Rest, 1, 8);
    Port := 443;
  end
  else if LowerCase(Copy(Rest, 1, 7)) = 'http://' then
  begin
    Secure := false;
    Delete(Rest, 1, 7);
    Port := 80;
  end
  else
    Exit;
  I := Pos('/', Rest);
  if I = 0 then
    I := Length(Rest) + 1;
  Host := Copy(Rest, 1, I - 1);
  Prefix := Copy(Rest, I, 200);
  while (Prefix <> '') and (Prefix[Length(Prefix)] = '/') do
    SetLength(Prefix, Length(Prefix) - 1);
  I := Pos(':', Host);
  if I > 0 then
  begin
    Port := StrToIntDef(Copy(Host, I + 1, 5), -1);
    SetLength(Host, I - 1);
  end;
  if (Host = '') or (Port <= 0) or (Port > 65535) or (Pos('@', Host) > 0) or (Pos('?', Prefix) > 0) or (Pos('#', Prefix) > 0) then
    Exit;
  if not Secure and (LowerCase(Host) <> 'localhost') and (Host <> '127.0.0.1') then
    Exit;
  Result := true;
end;

constructor TPhoneRelay.Create(Answer: TPhoneAnswerFunc; Room: TPhoneRoomEvent; Guest: TPhoneKeyFunc; Code: TPhoneRoomEvent; const Url, Token: string);
begin
  inherited Create(true);
  fAnswer := Answer;
  fOnRoom := Room;
  fGuest := Guest;
  fOnCode := Code;
  fToken := Token;
  fClient := TWebClient.Create('UltraStar 2027', false);
  if not SplitRelayUrl(Url, fSecure, fHost, fPort, fPrefix) then
    fHost := '';
end;

destructor TPhoneRelay.Destroy;
begin
  fClient.Free;
  inherited;
end;

procedure TPhoneRelay.Problem(const What: string);
begin
  if What <> fProblem then
    Log.LogWarn('Relay: ' + What, 'TPhone');
  fProblem := What;
end;

procedure TPhoneRelay.Pause(Ms: integer);
var
  Until_: QWord;
begin
  Until_ := GetTickCount64 + QWord(Ms);
  while not Terminated and (GetTickCount64 < Until_) do
    Sleep(50);
end;

procedure TPhoneRelay.SetCode(const Code: string);
begin
  if Code = fCode then
    Exit;
  fCode := Code;
  if Assigned(fOnCode) then
    fOnCode(Code);
end;

procedure TPhoneRelay.Stop;
begin
  Terminate;
  // ends a question that waits for the relay
  fClient.Cancel;
end;

function TPhoneRelay.Post(const Path: string; const Body: RawByteString; Seconds: integer; out Code: integer): RawByteString;
var
  Answer: TMemoryStream;
begin
  Result := '';
  Answer := TMemoryStream.Create;
  try
    // the relay never sends more than the calls of one round
    if not fClient.Ask('POST', fHost, fPort, fSecure, fPrefix + Path,
      'Content-Type: application/json'#13#10'Authorization: Bearer ' + fToken + #13#10, Body,
      Timeouts(5000, 10000, 20000, Seconds * 1000), Answer, 4 * 1024 * 1024, Code) then
      Code := 0
    else
      SetString(Result, PAnsiChar(Answer.Memory), Answer.Size);
  finally
    Answer.Free;
  end;
end;

function JsonText(const S: string): string;
begin
  Result := StringToJSONString(S);
end;

// reads a cover or the page for the relay, nothing larger than a cover
function ReadSmallFile(const Name: UTF8String): RawByteString;
var
  F: TFileStream;
begin
  Result := '';
  try
    F := TFileStream.Create(UTF8Decode(Name), fmOpenRead or fmShareDenyNone);
    try
      if (F.Size > 0) and (F.Size <= MAX_COVER_BYTES) then
      begin
        SetLength(Result, F.Size);
        F.ReadBuffer(Result[1], F.Size);
      end;
    finally
      F.Free;
    end;
  except
    Result := '';
  end;
end;

// the answers to one round of calls, as JSON for the relay
function TPhoneRelay.Handle(Calls: TJSONArray): RawByteString;
var
  I: integer;
  O: TJSONObject;
  C: TCall;
  A: TAnswer;
  Data: RawByteString;
  Item: string;
begin
  Result := '';
  for I := 0 to Min(Calls.Count, 100) - 1 do
  begin
    if not (Calls[I] is TJSONObject) then
      Continue;
    O := TJSONObject(Calls[I]);
    C.Method := O.Get('method', '');
    C.Url := Copy(O.Get('url', ''), 1, 300);
    C.Key := Copy(O.Get('key', ''), 1, 64);
    // the phone's address as the relay saw it, so the limits work for each phone
    C.Who := 'relay ' + Copy(O.Get('who', ''), 1, 64);
    C.Body := '';
    if C.Method = 'POST' then
      C.Body := Copy(O.Get('body', ''), 1, MAX_BODY + 1);
    if (C.Method = 'GET') or (C.Method = 'POST') then
      A := fAnswer(C)
    else
      A := NoAnswer(405);
    Data := A.Body;
    if (A.FileName <> '') and (Length(Result) > RELAY_ROUND_BYTES) then
    begin
      // enough for this round: the phone asks again
      A.Code := 503;
      A.Kind := '';
      A.Cache := 0;
      A.Page := false;
      A.FileName := '';
      Data := '';
    end;
    if A.FileName <> '' then
    begin
      Data := ReadSmallFile(A.FileName);
      if Data = '' then
      begin
        A.Code := 404;
        A.Kind := '';
        A.Page := false;
      end;
    end;
    Item := Format('{"id":%d,"code":%d,"kind":"%s","cache":%d,"page":%s,"b64":"%s"}',
      [O.Get('id', 0), A.Code, JsonText(A.Kind), A.Cache, BoolToStr(A.Page, 'true', 'false'), EncodeStringBase64(Data)]);
    if Result <> '' then
      Result := Result + ',';
    Result := Result + Item;
  end;
end;

procedure TPhoneRelay.Execute;
var
  Room, Replies, Guest: RawByteString;
  Answer: RawByteString;
  Code: integer;
  Data: TJSONData;
begin
  if fHost = '' then
  begin
    Problem('the address in config.ini is not https://...');
    Exit;
  end;
  Room := '';
  Replies := '';
  while not Terminated do
  begin
    if Room = '' then
    begin
      Answer := Post('/game/open', '{}', 15, Code);
      if Terminated then
        Break;
      Data := nil;
      if Code = 200 then
      try
        Data := GetJSON(Answer);
        if Data is TJSONObject then
          Room := OnlyHex(TJSONObject(Data).Get('room', ''), RELAY_ROOM_CHARS);
      except
        Room := '';
      end;
      Data.Free;
      if Length(Room) <> RELAY_ROOM_CHARS then
      begin
        Room := '';
        if Code = 401 then
          Problem('the relay does not know the token in config.ini')
        else if Code = 0 then
          Problem('the relay cannot be reached')
        else
          Problem('the relay answered ' + IntToStr(Code));
        Pause(RELAY_RETRY_MS);
        Continue;
      end;
      fOnRoom(Room);
      Log.LogStatus('Phones may also join through the relay', 'TPhone');
      if SysUtils.GetEnvironmentVariable('USDX_PHONE_TESTKEYS') = '1' then
        Log.LogStatus('Room ' + Room, 'TPhone');
      fProblem := '';
      Replies := '';
    end;

    Guest := '';
    if Assigned(fGuest) then
      Guest := OnlyHex(fGuest(), 64);
    Answer := Post('/game/' + Room + '/next', '{"replies":[' + Replies + '],"guest":"' + Guest + '"}', RELAY_WAIT_S, Code);
    Replies := '';
    if Terminated then
      Break;
    if (Code = 404) or (Code = 410) then
    begin
      // the room is gone, the TV gets a new code
      Room := '';
      SetCode('');
      fOnRoom('');
      Continue;
    end;
    if Code <> 200 then
    begin
      if Code = 0 then
        Problem('the relay cannot be reached')
      else
        Problem('the relay answered ' + IntToStr(Code));
      Pause(3000);
      Continue;
    end;
    Data := nil;
    try
      try
        Data := GetJSON(Answer);
      except
        Data := nil;
      end;
      if Data is TJSONObject then
        // an older relay knows no codes: then there is none
        SetCode(OnlyRoomCode(TJSONObject(Data).Get('code', '')));
      if (Data is TJSONObject) and (TJSONObject(Data).Find('calls') is TJSONArray) then
        Replies := Handle(TJSONArray(TJSONObject(Data).Find('calls')));
    except
      on E: Exception do
      begin
        Problem('a round failed: ' + E.Message);
        Replies := '';
      end;
    end;
    Data.Free;
  end;
  // the game ends: close the room, so that its code and its QR code end now and
  // not only after a quarter of an hour; briefly, a slow network must not hold up the end
  if Room <> '' then
    CloseRoom(Room);
end;

procedure TPhoneRelay.CloseRoom(const Room: string);
var
  Client: TWebClient;
  Answer: TMemoryStream;
  Code: integer;
begin
  Client := TWebClient.Create('UltraStar 2027', false);
  Answer := TMemoryStream.Create;
  try
    Client.Ask('POST', fHost, fPort, fSecure, fPrefix + '/game/' + Room + '/close',
      'Content-Type: application/json'#13#10'Authorization: Bearer ' + fToken + #13#10, '{}',
      Timeouts(1000, 1000, 1000, 1000), Answer, 4096, Code);
  except
    // nothing to do: the relay closes the room by itself later
  end;
  Answer.Free;
  Client.Free;
end;

end.
