// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestQueue;

// The waiting list of the second screen: the page sends commands, the game keeps the list.

{$MODE Delphi}
{$CODEPAGE UTF8}

interface

uses
  fpcunit,
  testregistry,
  Classes,
  SysUtils,
  USong;

type
  TQueueTest = class(TTestCase)
    private
      fSongs: array[0..2] of TSong;
      function Order: string;
      procedure Add(Song: integer; const More: string = '');
    protected
      procedure SetUp; override;
      procedure TearDown; override;
    published
      procedure AddsInOrder;
      procedure AddsFirst;
      procedure MovesAndRemoves;
      procedure SingersAreKnownOrGuests;
      procedure WrongCommandsChangeNothing;
      procedure KeepsTheSongWhenSongsAreReadAgain;
  end;

implementation

uses
  TestWorld,
  UCompanion,
  UDisplay,
  UPath,
  UPathUtils,
  UPlaylist,
  UProfiles,
  USongs;

procedure TQueueTest.SetUp;
var
  I: integer;
begin
  OpenSettings('');
  OpenScores;
  // no window here, only nobody may ask for nil
  if Display = nil then
    Display := TDisplay(TDisplay.NewInstance);
  // the constructor would read the songs of the user
  if Songs = nil then
  begin
    Songs := TSongs(TSongs.NewInstance);
    Songs.SongList := TList.Create;
  end;
  for I := 0 to 2 do
  begin
    fSongs[I] := MakeSong('Song ' + IntToStr(I), '#ARTIST:Somebody'#10'#MP3:song.mp3'#10'#BPM:120'#10'#GAP:1500'#10, ALL_KINDS);
    Songs.SongList.Add(fSongs[I]);
  end;
  if PlaylistMan = nil then
  begin
    PlaylistPath := Path(Fresh('queue-playlists'));
    PlaylistMan := TPlayListManager.Create;
  end;
  Companion := TCompanion.Create;
end;

procedure TQueueTest.TearDown;
begin
  FreeAndNil(Companion);
  Songs.SongList.Clear;
  CloseScores;
end;

function TQueueTest.Order: string;
var
  I: integer;
begin
  Result := '';
  for I := 0 to Companion.Queue.Count - 1 do
    Result := Result + Copy(Companion.SongOf(TQueued(Companion.Queue[I])).Title, 6, 1);
end;

procedure TQueueTest.Add(Song: integer; const More: string);
begin
  Companion.Run(Format('{"cmd":"add","song":%d%s}', [Song, More]));
end;

procedure TQueueTest.AddsInOrder;
begin
  AssertTrue('empty', Companion.Next = nil);
  Add(1);
  Add(0);
  Add(1);
  AssertEquals('the same song twice is fine', '101', Order);
  AssertTrue(Companion.SongOf(Companion.Next) = fSongs[1]);
end;

procedure TQueueTest.AddsFirst;
begin
  Add(1);
  Add(2, ',"first":true');
  AssertEquals('21', Order);
end;

procedure TQueueTest.MovesAndRemoves;
var
  ID: integer;
begin
  Add(0);
  Add(1);
  Add(2);
  ID := TQueued(Companion.Queue[2]).ID;
  Companion.Run(Format('{"cmd":"move","q":%d,"to":0}', [ID]));
  AssertEquals('201', Order);
  Companion.Run(Format('{"cmd":"move","q":%d,"to":99}', [ID]));
  AssertEquals('012', Order);
  Companion.Run(Format('{"cmd":"remove","q":%d}', [ID]));
  AssertEquals('01', Order);
  Companion.Run(Format('{"cmd":"remove","q":%d}', [ID])); // a second click
  AssertEquals('01', Order);
end;

procedure TQueueTest.SingersAreKnownOrGuests;
var
  P: TProfile;
  Q: TQueued;
begin
  P := TProfile.Create;
  P.Name := 'Eva';
  Profiles.Add(P);
  Add(0, Format(',"who":[%d,0,4711],"swap":true', [P.ID]));
  Q := Companion.Next;
  AssertEquals(3, Length(Q.Singers));
  AssertTrue(Q.Singer(0) = P);
  AssertTrue('guest', Q.Singer(1) = nil);
  AssertTrue('nobody knows 4711', Q.Singer(2) = nil);
  AssertTrue(Q.Swap);
  Companion.Run(Format('{"cmd":"singers","q":%d,"who":[]}', [Q.ID]));
  AssertEquals('one guest', 1, Length(Q.Singers));
  Companion.Run(Format('{"cmd":"singers","q":%d,"who":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]}', [Q.ID]));
  AssertEquals('not more than the game knows', 12, Length(Q.Singers));
end;

procedure TQueueTest.WrongCommandsChangeNothing;
begin
  Add(0);
  Add(-1);
  Add(3);
  Companion.Run('{"cmd":"move"}');
  Companion.Run('{"cmd":"fly","q":1}');
  Companion.Run('{}');
  Companion.Run('[1,2]');
  AssertEquals('0', Order);
end;

procedure TQueueTest.KeepsTheSongWhenSongsAreReadAgain;
var
  Old: TSong;
begin
  Add(0);
  Add(2);
  // song 0 is gone now, song 2 is in another place of the list
  Old := fSongs[0];
  Songs.SongList.Remove(Old);
  Companion.SongsChanged;
  AssertTrue('gone', Companion.SongOf(TQueued(Companion.Queue[0])) = nil);
  AssertTrue('still the same', Companion.SongOf(TQueued(Companion.Queue[1])) = fSongs[2]);
  Old.Free;
end;

initialization
  RegisterTest(TQueueTest);

end.
