// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestSpeech;

// What is read aloud, and the clicks before the singing begins.

{$MODE Delphi}

interface

uses
  fpcunit,
  testregistry,
  USong;

type
  TSpeechTest = class(TTestCase)
    published
      procedure NothingNewIsSilent;
      procedure OnlyTheFocus;
      procedure FromTheOutsideIn;
      procedure NotesAndKeysAreExtra;
      procedure NoDoubleFullStops;
      procedure OnlyNewRowsAfterScrolling;
  end;

  TCountInTest = class(TTestCase)
    private
      fSong: TSong;
      procedure Line(Track, Start, Duration: integer);
    protected
      procedure SetUp; override;
      procedure TearDown; override;
    published
      procedure BeatIsComfortable;
      procedure FourClicksAndThenTheNote;
      procedure NoClickAfterAJump;
      procedure IntroAndLongBreak;
      procedure ShortBreaksAreQuiet;
      procedure SomebodyElseStillSings;
      procedure NothingAfterTheLastNote;
      procedure PartOfASong;
  end;

implementation

uses
  UAccessibility,
  UCountIn,
  UMenu;

function Screen(const Place, Part, Focus: UTF8String): TSpoken;
begin
  Result := Default(TSpoken);
  Result.Place := Place;
  Result.Part := Part;
  Result.Focus := Focus;
end;

procedure TSpeechTest.NothingNewIsSilent;
begin
  AssertEquals('', AccChange(Screen('A', 'B', 'C'), Screen('A', 'B', 'C')));
end;

procedure TSpeechTest.OnlyTheFocus;
begin
  AssertEquals('D', AccChange(Screen('A', 'B', 'C'), Screen('A', 'B', 'D')));
end;

procedure TSpeechTest.FromTheOutsideIn;
begin
  AssertEquals('X. C', AccChange(Screen('A', 'B', 'C'), Screen('A', 'X', 'C')));
  AssertEquals('X. B. C', AccChange(Screen('A', 'B', 'C'), Screen('X', 'B', 'C')));
  AssertEquals('C', AccChange(Screen('A', 'B', 'C'), Screen('', '', 'C')));
end;

procedure TSpeechTest.NotesAndKeysAreExtra;
var
  S: TSpoken;
begin
  S := Screen('A', 'B', 'C');
  S.Note := 'N';
  S.More := 'M';
  AssertEquals('', AccChange(Screen('A', 'B', 'C'), S));
  AssertEquals('A. B. C. N. M', AccAll(S));
end;

procedure TSpeechTest.NoDoubleFullStops;
begin
  AssertEquals('Quit? All saved. OK', AccAll(Screen('Quit?', 'All saved.', 'OK')));
end;

procedure TSpeechTest.OnlyNewRowsAfterScrolling;

  procedure Check(Old, New, Total, First, Last: integer);
  var
    A, B: integer;
  begin
    AccFresh(Old, New, 8, Total, A, B);
    AssertEquals(First, A);
    AssertEquals(Last, B);
  end;

begin
  Check(-1, 0, 30, 0, 7);
  Check(-1, 0, 3, 0, 2);
  Check(0, 1, 30, 8, 8);
  Check(5, 4, 30, 4, 4);
  Check(0, 8, 30, 8, 15);
  Check(0, 22, 30, 22, 29); // to the end
  Check(22, 0, 30, 0, 7);
end;

// ---------------------------------------------------------------- count-in

// 240 beats a minute in the program = 4 in a second
procedure TCountInTest.SetUp;
begin
  fSong := TSong.Create;
  fSong.BPM := 240;
  fSong.GAP := 0;
  SetLength(fSong.Tracks, 2);
end;

procedure TCountInTest.TearDown;
begin
  fSong.Free;
end;

procedure TCountInTest.Line(Track, Start, Duration: integer);
var
  N: integer;
begin
  with fSong.Tracks[Track] do
  begin
    N := Length(Lines);
    SetLength(Lines, N + 1);
    SetLength(Lines[N].Notes, 1);
    Lines[N].Notes[0].StartBeat := Start;
    Lines[N].Notes[0].Duration := Duration;
  end;
end;

procedure TCountInTest.BeatIsComfortable;
var
  I: integer;
begin
  AssertEquals(0.5, CountBeat(480), 0.0001); // 120 in the song
  AssertEquals(0.5, CountBeat(960), 0.0001); // the same song with doubled numbers
  AssertEquals(0, CountBeat(0), 0.0001);
  for I := 40 to 3000 do
    AssertTrue((CountBeat(I) >= 0.4) and (CountBeat(I) < 0.8));
end;

procedure TCountInTest.FourClicksAndThenTheNote;
var
  C: TCountIn;
  I, N, Next: integer;
begin
  C.Clear;
  Next := 4;
  for I := 0 to 1100 do // the note is at 10 s, a click every 0.5 s
  begin
    N := C.Click(I / 100, 10, 0.5);
    if N = 0 then
      Continue;
    AssertEquals(Next, N);
    AssertEquals('in time', 10 - N * 0.5, I / 100, 0.0151);
    Dec(Next);
  end;
  AssertEquals('all four', 0, Next);
end;

procedure TCountInTest.NoClickAfterAJump;
var
  C: TCountIn;
begin
  C.Clear;
  AssertEquals(0, C.Click(1, 10, 0.5));
  AssertEquals(0, C.Click(8.9, 10, 0.5));
  AssertEquals(2, C.Click(9.01, 10, 0.5));
  AssertEquals(0, C.Click(9.02, -1, 0.5));
  AssertEquals(0, C.Click(9.51, 10, 0.5));
end;

procedure TCountInTest.IntroAndLongBreak;
begin
  Line(0, 40, 4);  // 10 s to 11 s
  Line(0, 80, 4);  // 20 s
  AssertEquals(10, NextEntry(fSong, 1, 0), 0.001);
  AssertEquals(10, NextEntry(fSong, 1, 9.9), 0.001);
  AssertEquals(20, NextEntry(fSong, 1, 12), 0.001);
end;

procedure TCountInTest.ShortBreaksAreQuiet;
begin
  Line(0, 12, 4);  // 3 s to 4 s
  Line(0, 28, 4);  // 7 s
  AssertEquals(-1, NextEntry(fSong, 1, 0), 0.001);
  AssertEquals(-1, NextEntry(fSong, 1, 5), 0.001);
end;

procedure TCountInTest.SomebodyElseStillSings;
begin
  Line(0, 0, 4);
  Line(0, 80, 4);  // 20 s
  Line(1, 0, 72);  // until 18 s
  AssertEquals('both parts', -1, NextEntry(fSong, 3, 10), 0.001);
  AssertEquals('only the first', 20, NextEntry(fSong, 1, 10), 0.001);
end;

procedure TCountInTest.NothingAfterTheLastNote;
begin
  Line(0, 40, 4);
  AssertEquals(-1, NextEntry(fSong, 1, 30), 0.001);
end;

// a round of a party begins in the middle: what is before and after it does not count
procedure TCountInTest.PartOfASong;
begin
  Line(0, 32, 4);  // 8 s to 9 s
  Line(0, 48, 4);  // 12 s, the part begins
  Line(0, 60, 4);  // 15 s
  Line(0, 100, 4); // 25 s, after the part
  AssertEquals('whole song', -1, NextEntry(fSong, 1, 10), 0.001);
  AssertEquals('begins', 12, NextEntry(fSong, 1, 7, 48, 64), 0.001);
  AssertEquals('short break', -1, NextEntry(fSong, 1, 13.5, 48, 64), 0.001);
  AssertEquals('over', -1, NextEntry(fSong, 1, 17, 48, 64), 0.001);
end;

initialization
  RegisterTests([TSpeechTest, TCountInTest]);

end.
