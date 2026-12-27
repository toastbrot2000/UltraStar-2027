// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestPhone;

// Phones as remote controls: the QR code, the keys, and what guests and the host may do.

{$MODE Delphi}
{$CODEPAGE UTF8}

interface

uses
  fpcunit,
  testregistry,
  Classes,
  SysUtils,
  UPhone,
  UPhoneAccess,
  UPhoneRelay,
  USong;

type
  TPhoneTest = class(TTestCase)
    private
      fSongs: array[0..7] of TSong;
    protected
      procedure SetUp; override;
      procedure TearDown; override;
    published
      procedure QRCodeAsTheReference;
      procedure QRCodeTooLong;
      procedure KeysDecideTheRole;
      procedure NamesAreCleaned;
      procedure OnlyAddresses;
      procedure GuestsWish;
      procedure GuestsOfOneHomeWish;
      procedure GuestsMayNotSteer;
      procedure HostAcceptsAndRejects;
      procedure BrokenCommands;
      procedure TurnsOffAtOnce;
      procedure OnlyWithKey;
      procedure OnlyThePageAndTheApi;
      procedure PicturesHaveTheirOwnKey;
      procedure TooManyQuestions;
      procedure WrongKeysBlock;
      procedure CommandsNeedBodyAndHeader;
      procedure NewKeysEndOldCodes;
      procedure RelayAddresses;
    procedure RoomCodes;
    private
      fG, fH, fC: string;
      function Ask(const Url, Key: string; const Who: string = 'p1'; const Method: string = 'GET'; const Body: RawByteString = ''): TAnswer;
      procedure FreshKeys;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  {$ENDIF}
  ssockets,
  TestWorld,
  UIni,
  UCompanion,
  UDisplay,
  UPath,
  UPathUtils,
  UPlaylist,
  UQRCode,
  USongs;

function RandomHexForTest(N: integer): string;
begin
  Result := LowerCase(IntToHex(N, 32));
end;

const
  // made by the reference library segno (Python), version 4, level M, mask 2
  REFERENCE =
    '111111100000001000010111101111111' +
    '100000100110001111000110101000001' +
    '101110101101101010110111001011101' +
    '101110101000111101101010101011101' +
    '101110101100110011010001001011101' +
    '100000101011101101101100101000001' +
    '111111101010101010101010101111111' +
    '000000001000101110101100000000000' +
    '101111100010110101101000001111100' +
    '100011000111001010010101111101111' +
    '011101110111011111000010001010100' +
    '000011011000100000001100100011101' +
    '010001101010100101101000100011000' +
    '101111000111010011010011011100111' +
    '000111101011000110100010000011010' +
    '011111011011001000101101110000100' +
    '010010100000111101101000000111001' +
    '100111000110000001010111111101111' +
    '110001101010110110100100101010100' +
    '101001011000111010111101010011110' +
    '110100110101011001111001110011000' +
    '101111000101111010010111001101101' +
    '101101110010011100101100101110110' +
    '100111011101011000010111110000101' +
    '101011110100111101100000111111011' +
    '000000001010001001010110100010111' +
    '111111100110000110100101101010100' +
    '100000101001001010000110100010100' +
    '101110101001110101001000111111000' +
    '101110101111111010110110000111111' +
    '101110101000000111100100111101100' +
    '100000100000101100110100000110100' +
    '111111101010010111101001110111010';

procedure TPhoneTest.SetUp;
var
  I: integer;
begin
  OpenSettings('');
  OpenScores;
  if Display = nil then
    Display := TDisplay(TDisplay.NewInstance);
  if Songs = nil then
  begin
    Songs := TSongs(TSongs.NewInstance);
    Songs.SongList := TList.Create;
  end;
  for I := 0 to High(fSongs) do
  begin
    fSongs[I] := MakeSong('Song ' + IntToStr(I), '#ARTIST:Somebody'#10'#MP3:song.mp3'#10'#BPM:120'#10'#GAP:1500'#10, ALL_KINDS);
    Songs.SongList.Add(fSongs[I]);
  end;
  if PlaylistMan = nil then
  begin
    PlaylistPath := Path(Fresh('phone-playlists'));
    PlaylistMan := TPlayListManager.Create;
  end;
  Companion := TCompanion.Create;
  Phone := TPhone.Create; // off in the settings: no server
end;

procedure TPhoneTest.TearDown;
begin
  FreeAndNil(Phone);
  FreeAndNil(Companion);
  Songs.SongList.Clear;
  CloseScores;
end;

procedure TPhoneTest.QRCodeAsTheReference;
var
  Q: TQRCode;
  S: string;
  X, Y: integer;
begin
  Q := MakeQR('http://192.168.100.42:8127/#g=0123456789abcdef0123456789abcdef', qlMedium, 4, 2);
  AssertEquals('size', 33, Q.Size);
  S := '';
  for Y := 0 to Q.Size - 1 do
    for X := 0 to Q.Size - 1 do
      if Q.IsDark(X, Y) then
        S := S + '1'
      else
        S := S + '0';
  AssertEquals(REFERENCE, S);
  Q := MakeQR('http://192.168.100.42:8127/#g=0123456789abcdef0123456789abcdef');
  AssertEquals('the smallest that fits', 4, Q.Version);
end;

procedure TPhoneTest.QRCodeTooLong;
begin
  AssertEquals(0, MakeQR(StringOfChar('a', 400)).Size);
end;

procedure TPhoneTest.KeysDecideTheRole;
const
  G = '0123456789abcdef0123456789abcdef';
  H = 'fedcba9876543210fedcba9876543210';
begin
  AssertTrue(KeyRole(G, G, H) = prGuest);
  AssertTrue(KeyRole(H, G, H) = prHost);
  AssertTrue(KeyRole('', G, H) = prNone);
  AssertTrue(KeyRole(Copy(G, 1, 31), G, H) = prNone);
  AssertTrue(KeyRole(G + '0', G, H) = prNone);
  AssertTrue('turned off: no keys', KeyRole('', '', '') = prNone);
end;

procedure TPhoneTest.NamesAreCleaned;
begin
  AssertEquals('Anna', CleanName('  Anna '));
  AssertEquals('An na', CleanName('An'#7'na'));
  AssertEquals('no turning the text around', 'evil txt', CleanName('evil'#$E2#$80#$AE'txt'));
  AssertEquals(24, Length(UTF8Decode(CleanName(StringOfChar('x', 40)))));
  AssertEquals('Jürgen', CleanName('Jürgen'));
end;

procedure TPhoneTest.OnlyAddresses;
begin
  AssertTrue(HostAllowed('192.168.100.42:8127'));
  AssertTrue(HostAllowed('127.0.0.1:8127'));
  AssertTrue(HostAllowed('localhost:8127'));
  AssertTrue(HostAllowed('[::1]:8127'));
  AssertFalse(HostAllowed('evil.example:8127'));
  AssertFalse(HostAllowed('192.168.100.42.nip.io'));
  AssertFalse(HostAllowed(''));
end;

procedure TPhoneTest.GuestsWish;
var
  I: integer;
begin
  AssertEquals('ok', Phone.Run(prGuest, 'a', '{"cmd":"wish","song":1,"name":"Anna","by":"ab12"}'));
  AssertEquals(1, Phone.Wishes.Count);
  AssertEquals('Anna', TWish(Phone.Wishes[0]).Name);
  // the same song again is a vote, once for each phone
  AssertEquals('voted', Phone.Run(prGuest, 'b', '{"cmd":"wish","song":1,"name":"Ben","by":"cd34"}'));
  AssertEquals(1, Phone.Wishes.Count);
  AssertEquals(2, TWish(Phone.Wishes[0]).Votes);
  AssertEquals('Anna,Ben', TWish(Phone.Wishes[0]).Names.CommaText);
  AssertEquals('dup', Phone.Run(prGuest, 'b', '{"cmd":"wish","song":1,"by":"cd34"}'));
  AssertEquals('dup', Phone.Run(prGuest, 'c', '{"cmd":"wish","song":1,"by":"ab12"}'));
  AssertEquals('slow', Phone.Run(prGuest, 'a', '{"cmd":"wish","song":2}'));
  AssertEquals('gone', Phone.Run(prGuest, 'b', '{"cmd":"wish","song":99}'));
  AssertEquals('gone', Phone.Run(prGuest, 'b', '{"cmd":"wish","song":-1}'));
  // five each, then the others still may
  for I := 2 to 6 do
  begin
    TWish(Phone.Wishes[Phone.Wishes.Count - 1]).Time := 1;
    Phone.Run(prGuest, 'a', Format('{"cmd":"wish","song":%d}', [I]));
  end;
  AssertEquals(5, Phone.Wishes.Count);
  AssertEquals('many', Phone.Run(prGuest, 'a', '{"cmd":"wish","song":7}'));
  AssertEquals('ok', Phone.Run(prGuest, 'b', '{"cmd":"wish","song":7}'));
  Companion.Run('{"cmd":"add","song":0}');
  AssertEquals('queued', Phone.Run(prGuest, 'c', '{"cmd":"wish","song":0}'));
end;

// through the relay everybody in one Wi-Fi comes from the same address
procedure TPhoneTest.GuestsOfOneHomeWish;
var
  I: integer;
begin
  for I := 1 to 7 do
    AssertEquals('ok', Phone.Run(prGuest, 'relay 1.2.3.4', Format('{"cmd":"wish","song":%d,"by":"a%d"}', [I, I])));
  AssertEquals('the gap is for each phone', 'slow', Phone.Run(prGuest, 'relay 1.2.3.4', '{"cmd":"wish","song":0,"by":"a7"}'));
end;

procedure TPhoneTest.GuestsMayNotSteer;
var
  C: string;
begin
  Phone.Run(prGuest, 'a', '{"cmd":"wish","song":1}');
  for C in ['accept', 'play', 'reject', 'add', 'start', 'remove', 'top', 'pause', 'skip', 'stop', 'key'] do
    AssertEquals(C, 'denied', Phone.Run(prGuest, 'a', '{"cmd":"' + C + '","id":1,"song":2,"q":1,"key":"down"}'));
  AssertEquals(1, Phone.Wishes.Count);
  AssertEquals(0, Companion.Queue.Count);
end;

procedure TPhoneTest.HostAcceptsAndRejects;
var
  ID: integer;
begin
  Phone.Run(prGuest, 'a', '{"cmd":"wish","song":3}');
  Phone.Run(prGuest, 'b', '{"cmd":"wish","song":4}');
  ID := TWish(Phone.Wishes[0]).ID;
  AssertEquals('ok', Phone.Run(prHost, 'h', Format('{"cmd":"accept","id":%d}', [ID])));
  AssertEquals(1, Companion.Queue.Count);
  AssertTrue(Companion.SongOf(Companion.Next) = fSongs[3]);
  AssertEquals('gone', Phone.Run(prHost, 'h', Format('{"cmd":"accept","id":%d}', [ID])));
  ID := TWish(Phone.Wishes[0]).ID;
  AssertEquals('ok', Phone.Run(prHost, 'h', Format('{"cmd":"reject","id":%d}', [ID])));
  AssertEquals(0, Phone.Wishes.Count);
  AssertEquals(1, Companion.Queue.Count);
  AssertEquals('ok', Phone.Run(prHost, 'h', '{"cmd":"add","song":5,"first":true}'));
  AssertTrue(Companion.SongOf(Companion.Next) = fSongs[5]);
  AssertEquals('gone', Phone.Run(prHost, 'h', '{"cmd":"add","song":500}'));
end;

procedure TPhoneTest.BrokenCommands;
begin
  AssertEquals('bad', Phone.Run(prHost, 'h', '{"cmd":'));
  AssertEquals('bad', Phone.Run(prHost, 'h', '[1,2]'));
  AssertEquals('bad', Phone.Run(prHost, 'h', '{"cmd":"nonsense"}'));
  AssertEquals('not a number', 'gone', Phone.Run(prGuest, 'a', '{"cmd":"wish","song":"x"}'));
  AssertEquals(0, Phone.Wishes.Count);
end;

// a phone that keeps its connection open must not hold up switching off or quitting
procedure TPhoneTest.TurnsOffAtOnce;
var
  Until_, Start: QWord;
  Idle: TInetSocket;
  Line: string;
begin
  {$IFDEF MSWINDOWS}
  SetEnvironmentVariable('USDX_PHONE_BIND', '127.0.0.1'); // no question of the firewall
  {$ENDIF}
  Ini.Phone := 1;
  Phone.Apply;
  Until_ := GetTickCount64 + 5000;
  while (Phone.Port = 0) and (GetTickCount64 < Until_) do
    Sleep(20);
  AssertTrue('the server is up', Phone.Port > 0);
  Idle := TInetSocket.Create('127.0.0.1', Phone.Port);
  try
    Line := 'GET /state HTTP/1.1'#13#10; // and then nothing more, as a phone that hangs
    Idle.WriteBuffer(Line[1], Length(Line));
    Sleep(300);
    Start := GetTickCount64;
    Ini.Phone := 0;
    Phone.Apply;
    AssertTrue(Format('switched off in %d ms', [GetTickCount64 - Start]), GetTickCount64 - Start < 2000);
  finally
    Idle.Free;
  end;
end;

// ---------------------------------------------------------------- access rules

function TPhoneTest.Ask(const Url, Key: string; const Who: string; const Method: string; const Body: RawByteString): TAnswer;
var
  C: TCall;
begin
  C.Method := Method;
  C.Url := Url;
  C.Key := Key;
  C.Who := Who;
  C.Body := Body;
  Result := Phone.Answer(C);
end;

procedure TPhoneTest.FreshKeys;
begin
  Phone.Renew;
  Phone.Keys(fG, fH, fC);
  AssertEquals(32, Length(fG));
  AssertTrue('three different keys', (fG <> fH) and (fG <> fC) and (fH <> fC));
end;

procedure TPhoneTest.OnlyWithKey;
var
  A: TAnswer;
begin
  FreshKeys;
  AssertEquals('no key', 403, Ask('/api/state', '').Code);
  AssertEquals('wrong key', 403, Ask('/api/state', StringOfChar('0', 32)).Code);
  AssertEquals('picture key opens nothing else', 403, Ask('/api/state', fC).Code);
  A := Ask('/api/state', fG);
  AssertEquals(200, A.Code);
  AssertTrue('guest', Pos('"role":"guest"', A.Body) = 2);
  AssertTrue('guests do not see the host part', Pos('"host":', A.Body) = 0);
  A := Ask('/api/state', fH);
  AssertTrue('host', Pos('"role":"host"', A.Body) = 2);
  AssertEquals(200, Ask('/api/songs', fG).Code);
end;

procedure TPhoneTest.OnlyThePageAndTheApi;
var
  A: TAnswer;
  U: string;
begin
  FreshKeys;
  A := Ask('/', '');
  AssertEquals(200, A.Code);
  AssertTrue('the page gets the strict policy', A.Page);
  AssertTrue(Pos('phone' + PathDelim + 'index.html', A.FileName) + Pos('phone/index.html', A.FileName) > 0);
  AssertEquals(200, Ask('/index.html?x=1', '').Code);
  AssertEquals(200, Ask('/font', '').Code);
  for U in ['/../config.ini', '/phone/index.html', '/Ultrastar.db', '/api/../config.ini', '/api/state/../../x',
            'api/state', '', '/%2e%2e/config.ini', '/companion/index.html'] do
  begin
    A := Ask(U, fH);
    AssertTrue(U, (A.Code = 404) and (A.FileName = ''));
  end;
  AssertEquals('long', 404, Ask('/api/' + StringOfChar('a', 300), fH).Code);
  AssertEquals('unknown api', 404, Ask('/api/nothing', fH).Code);
end;

procedure TPhoneTest.PicturesHaveTheirOwnKey;
begin
  FreshKeys;
  AssertEquals('no key', 403, Ask('/api/cover/0', '').Code);
  AssertEquals('guest key as header is not enough', 403, Ask('/api/cover/0', fG).Code);
  AssertEquals('guest key in the address is not enough', 403, Ask('/api/cover/0?k=' + fG, '').Code);
  AssertEquals('right key, the test songs have no pictures', 404, Ask('/api/cover/0?k=' + fC, '').Code);
  AssertEquals('not a number', 404, Ask('/api/cover/x?k=' + fC, '').Code);
  AssertEquals('only GET', 404, Ask('/api/cover/0?k=' + fC, '', 'p1', 'POST').Code);
end;

procedure TPhoneTest.TooManyQuestions;
var
  I: integer;
begin
  FreshKeys;
  for I := 1 to MAX_REQUESTS do
    AssertEquals(200, Ask('/api/state', fG, 'busy').Code);
  AssertEquals('one too many', 429, Ask('/api/state', fG, 'busy').Code);
  AssertEquals('pictures count apart', 404, Ask('/api/cover/0?k=' + fC, '', 'busy').Code);
  AssertEquals('other phones still may', 200, Ask('/api/state', fG, 'calm').Code);
  for I := 2 to MAX_COVERS do
    Ask('/api/cover/0?k=' + fC, '', 'pics');
  Ask('/api/cover/0?k=' + fC, '', 'pics');
  AssertEquals('one picture too many', 429, Ask('/api/cover/0?k=' + fC, '', 'pics').Code);
end;

procedure TPhoneTest.WrongKeysBlock;
var
  I: integer;
begin
  FreshKeys;
  for I := 1 to MAX_FAILS do
    AssertEquals(403, Ask('/api/state', RandomHexForTest(I), 'guesser').Code);
  AssertEquals('blocked, even with the right key', 429, Ask('/api/state', fG, 'guesser').Code);
  AssertEquals('only that address', 200, Ask('/api/state', fG, 'other').Code);
end;

procedure TPhoneTest.CommandsNeedBodyAndHeader;
begin
  FreshKeys;
  AssertEquals('empty', 413, Ask('/api/do', fH, 'p1', 'POST', '').Code);
  AssertEquals('too large', 413, Ask('/api/do', fH, 'p1', 'POST', StringOfChar('x', MAX_BODY + 1)).Code);
  AssertEquals('not GET', 404, Ask('/api/do', fH, 'p1', 'GET', '{"cmd":"pause"}').Code);
  AssertEquals('without the header', 403, Ask('/api/do', '', 'p1', 'POST', '{"cmd":"pause"}').Code);
end;

procedure TPhoneTest.RelayAddresses;
var
  S: boolean;
  H, P: string;
  N: integer;
begin
  AssertTrue(SplitRelayUrl('https://relay.example.org', S, H, N, P));
  AssertTrue(S and (H = 'relay.example.org') and (N = 443) and (P = ''));
  AssertTrue(SplitRelayUrl(' https://relay.example.org:8443/base/ ', S, H, N, P));
  AssertTrue((N = 8443) and (P = '/base'));
  AssertTrue('plain only on this computer', SplitRelayUrl('http://127.0.0.1:8787', S, H, N, P));
  AssertFalse(S);
  AssertFalse(SplitRelayUrl('http://relay.example.org', S, H, N, P));
  AssertFalse(SplitRelayUrl('ftp://relay.example.org', S, H, N, P));
  AssertFalse(SplitRelayUrl('https://user@relay.example.org', S, H, N, P));
  AssertFalse(SplitRelayUrl('https://relay.example.org/x?y', S, H, N, P));
  AssertFalse(SplitRelayUrl('https://relay.example.org:99999', S, H, N, P));
  AssertFalse(SplitRelayUrl('https://', S, H, N, P));
  AssertFalse(SplitRelayUrl('', S, H, N, P));
end;

procedure TPhoneTest.RoomCodes;
begin
  AssertEquals('K7PMX', OnlyRoomCode('K7PMX'));
  AssertEquals('as the relay may make them longer', 'CDFH2345', OnlyRoomCode('CDFH2345'));
  AssertEquals('lower case is not what the relay sends', '', OnlyRoomCode('k7pmx'));
  AssertEquals('a vowel', '', OnlyRoomCode('KAPMX'));
  AssertEquals('look-alikes', '', OnlyRoomCode('K0PMX'));
  AssertEquals('too short', '', OnlyRoomCode('K7P'));
  AssertEquals('too long', '', OnlyRoomCode('K7PMXK7PM'));
  AssertEquals('', OnlyRoomCode('K7 PM'));
  AssertEquals('', OnlyRoomCode('<b>X'));
end;

procedure TPhoneTest.NewKeysEndOldCodes;
var
  G, H: string;
begin
  FreshKeys;
  G := fG;
  H := fH;
  FreshKeys;
  AssertEquals(403, Ask('/api/state', G).Code);
  AssertEquals(403, Ask('/api/state', H).Code);
  AssertEquals(200, Ask('/api/state', fG).Code);
end;

initialization
  RegisterTest(TPhoneTest);
end.
