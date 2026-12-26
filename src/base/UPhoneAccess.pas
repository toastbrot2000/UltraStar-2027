// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UPhoneAccess;

{*
 * Who may ask the game what, from a phone: the same rules in the home network
 * and through the relay.
 *
 * Every question needs one of two random keys. The guests' key is in the QR
 * code, the host's only in a second code that the TV shows on request; the
 * covers have a third key that opens nothing else. TPhoneLimits counts the
 * questions of every address and blocks one that keeps guessing keys.
 *
 * Everything here may be used from any thread.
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
  TPhoneRole = (prNone, prGuest, prHost);

  // one question of a phone, from the home network or through the relay
  TCall = record
    Method, Url, Key: string;
    Who: string;             // where it came from, for the limits
    Body: RawByteString;
  end;

  TAnswer = record
    Code: integer;
    Kind: string;            // content type, '' = none
    Cache: integer;          // seconds the phone may keep it, 0 = not at all
    Page: boolean;           // the page itself, it gets the strict policy
    FileName: UTF8String;    // send this file instead of Body
    Body: RawByteString;
  end;

  // questions of each address in WINDOW_MS
  TPhoneLimits = class
    private
      fLock: SyncObjs.TCriticalSection;
      fList: TStringList;    // address=TLimit
    public
      constructor Create;
      destructor Destroy; override;
      // false = too many from there; Failed counts a wrong key and is always false
      function Allow(const Who: string; Cover, Failed: boolean): boolean;
  end;

const
  // limits of the phones' questions, the same in the home network and through the relay
  MAX_BODY = 2048;        // bytes of a command
  WINDOW_MS = 10000;      // requests of one address in ten seconds; a phone asks about seven times
  MAX_REQUESTS = 120;
  MAX_COVERS = 150;
  MAX_FAILS = 20;         // wrong keys, then the address waits
  BLOCK_MS = 60000;
  MAX_COVER_BYTES = 2 * 1024 * 1024;
  MAX_NAME = 24;          // characters of a name a guest types
  // for the page itself, in the home network and through the relay
  PAGE_POLICY = 'default-src ''none''; img-src ''self'' data:; font-src ''self''; connect-src ''self''; script-src ''unsafe-inline''; ' +
    'style-src ''unsafe-inline''; manifest-src ''none''; base-uri ''none''; form-action ''none''; frame-ancestors ''none''';

function NoAnswer(Code: integer): TAnswer;
function RandomHex(Count: integer): string;  // Count random bytes as hex
function SameKey(const A, B: string): boolean;
function KeyRole(const Given, GuestKey, HostKey: string): TPhoneRole;
function CleanName(const S: UTF8String): UTF8String;
function HostAllowed(const Host: string): boolean;
function OnlyHex(const S: string; Max: integer): string;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  {$ENDIF}
  Math,
  SysUtils;

type
  TLimit = class
    Since: QWord;
    Requests, Covers, Fails: integer;
    BlockedUntil: QWord;
  end;

function NoAnswer(Code: integer): TAnswer;
begin
  Result.Code := Code;
  Result.Kind := '';
  Result.Cache := 0;
  Result.Page := false;
  Result.FileName := '';
  Result.Body := '';
end;

{$IFDEF MSWINDOWS}
function SystemFunction036(Buffer: Pointer; Length: ULONG): BOOLEAN; stdcall; external 'advapi32.dll';
{$ENDIF}

function RandomHex(Count: integer): string;
var
  Bytes: array of byte;
  I: integer;
  {$IFNDEF MSWINDOWS}
  F: TFileStream;
  {$ENDIF}
  Ok: boolean;
begin
  SetLength(Bytes, Count);
  Ok := false;
  {$IFDEF MSWINDOWS}
  Ok := SystemFunction036(@Bytes[0], Count);
  {$ELSE}
  try
    F := TFileStream.Create('/dev/urandom', fmOpenRead);
    try
      Ok := F.Read(Bytes[0], Count) = Count;
    finally
      F.Free;
    end;
  except
    Ok := false;
  end;
  {$ENDIF}
  if not Ok then
    raise Exception.Create('no random numbers');
  Result := '';
  for I := 0 to Count - 1 do
    Result := Result + LowerCase(IntToHex(Bytes[I], 2));
end;

// the same time for every key, so that nobody learns a key bit by bit
function SameKey(const A, B: string): boolean;
var
  I, D: integer;
begin
  if (Length(A) <> Length(B)) or (A = '') then
    Exit(false);
  D := 0;
  for I := 1 to Length(A) do
    D := D or (Ord(A[I]) xor Ord(B[I]));
  Result := D = 0;
end;

function KeyRole(const Given, GuestKey, HostKey: string): TPhoneRole;
begin
  Result := prNone;
  if SameKey(Given, HostKey) then
    Result := prHost
  else if SameKey(Given, GuestKey) then
    Result := prGuest;
end;

// a name for the TV: no control characters, no surrounding spaces, not too long
function CleanName(const S: UTF8String): UTF8String;
var
  U: UnicodeString;
  I: integer;
begin
  U := UTF8Decode(S);
  Result := '';
  for I := 1 to Length(U) do
    if (Ord(U[I]) < 32) or (Ord(U[I]) = 127) or ((Ord(U[I]) >= $200B) and (Ord(U[I]) <= $202E)) or
      ((Ord(U[I]) >= $2066) and (Ord(U[I]) <= $2069)) or (Ord(U[I]) = $FEFF) then
      U[I] := ' ';
  U := Trim(U);
  if Length(U) > MAX_NAME then
    U := Trim(Copy(U, 1, MAX_NAME));
  // a lone half of a pair would break the text
  if (Length(U) > 0) and (Ord(U[Length(U)]) >= $D800) and (Ord(U[Length(U)]) <= $DBFF) then
    SetLength(U, Length(U) - 1);
  Result := UTF8Encode(U);
end;

// only addresses, never names: a website that points its own name at this
// computer must not be able to talk to the game
function HostAllowed(const Host: string): boolean;
var
  I: integer;
  H: string;
begin
  H := Host;
  I := LastDelimiter(':', H);
  if (I > 0) and (Pos(']', H) < I) then
    H := Copy(H, 1, I - 1);
  if H = '' then
    Exit(false);
  if (H = 'localhost') or ((H[1] = '[') and (H[Length(H)] = ']')) then
    Exit(true);
  for I := 1 to Length(H) do
    if not (H[I] in ['0'..'9', '.']) then
      Exit(false);
  Result := true;
end;

function OnlyHex(const S: string; Max: integer): string;
var
  I: integer;
begin
  Result := '';
  for I := 1 to Min(Length(S), Max) do
    if S[I] in ['0'..'9', 'a'..'f'] then
      Result := Result + S[I];
end;

// ---------------------------------------------------------------- limits

constructor TPhoneLimits.Create;
begin
  fLock := SyncObjs.TCriticalSection.Create;
  fList := TStringList.Create;
  fList.Sorted := true;
end;

destructor TPhoneLimits.Destroy;
var
  I: integer;
begin
  for I := 0 to fList.Count - 1 do
    fList.Objects[I].Free;
  fList.Free;
  fLock.Free;
  inherited;
end;

function TPhoneLimits.Allow(const Who: string; Cover, Failed: boolean): boolean;
var
  I: integer;
  L: TLimit;
  Now_: QWord;
begin
  Now_ := GetTickCount64;
  fLock.Acquire;
  try
    if not fList.Find(Who, I) then
    begin
      // somebody keeps changing the address: forget the oldest ones
      if fList.Count > 500 then
      begin
        fList.Objects[0].Free;
        fList.Delete(0);
      end;
      L := TLimit.Create;
      L.Since := Now_;
      fList.AddObject(Who, L);
    end
    else
      L := TLimit(fList.Objects[I]);
    if Now_ < L.BlockedUntil then
      Exit(false);
    if Now_ - L.Since > WINDOW_MS then
    begin
      L.Since := Now_;
      L.Requests := 0;
      L.Covers := 0;
      L.Fails := 0;
    end;
    if Failed then
    begin
      Inc(L.Fails);
      if L.Fails >= MAX_FAILS then
        L.BlockedUntil := Now_ + BLOCK_MS;
      Exit(false);
    end;
    if Cover then
    begin
      Inc(L.Covers);
      Result := L.Covers <= MAX_COVERS;
    end
    else
    begin
      Inc(L.Requests);
      Result := L.Requests <= MAX_REQUESTS;
    end;
  finally
    fLock.Release;
  end;
end;

end.
