// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestPartyTitles;

// The titles at the end of a party.

{$MODE Delphi}

interface

uses
  fpcunit,
  testregistry,
  SysUtils,
  UPartyRules,
  UPartyTitles;

type
  TPartyTitlesTest = class(TTestCase)
    private
      R: TPartyRules;
      A, B, C: TGuest;
      procedure Duel(X, Y: TGuest; PX, PY: integer);
      function Find(const T: TTitles; Kind: TTitleKind; out Title: TTitle): boolean;
    protected
      procedure SetUp; override;
      procedure TearDown; override;
    published
      procedure NothingSpecialNoTitles;
      procedure TwoWinsInARow;
      procedure ARoundWithoutYouKeepsTheRun;
      procedure BetterThanUsual;
      procedure EveryTitleToSomebodyElse;
      procedure SongOfTheNightOnlyForTheBest;
      procedure OfTwoEqualFewerStarsFirst;
      procedure TakingARoundBackTakesItsTitle;
      procedure OnlySungSongsForTheSongOfTheNight;
  end;

implementation

procedure TPartyTitlesTest.SetUp;
begin
  R := TPartyRules.Create;
  R.Mics := 2;
  R.Clear;
  A := R.Add('A', pointer(1));
  B := R.Add('B', pointer(2));
  C := R.Add('C', pointer(3));
end;

procedure TPartyTitlesTest.TearDown;
begin
  R.Free;
end;

procedure TPartyTitlesTest.Duel(X, Y: TGuest; PX, PY: integer);
var
  Rd: TRound;
begin
  Rd := Default(TRound);
  Rd.Kind := rkDuel;
  Rd.Size := 2;
  Rd.Helper := -1;
  Rd.Who[0] := X;
  Rd.Who[1] := Y;
  R.Book(Rd, R.Judge(Rd, PX, PY));
end;

function TPartyTitlesTest.Find(const T: TTitles; Kind: TTitleKind; out Title: TTitle): boolean;
var
  I: integer;
begin
  Result := false;
  for I := 0 to High(T) do
    if T[I].Kind = Kind then
    begin
      Title := T[I];
      Exit(true);
    end;
end;

procedure TPartyTitlesTest.NothingSpecialNoTitles;
var
  T: TTitle;
begin
  Duel(A, B, 5000, 5000);
  AssertFalse('a draw is no run', Find(PartyTitles(R), tkStreak, T));
  AssertFalse('nobody knows what is usual', Find(PartyTitles(R), tkRising, T));
  AssertTrue('a song alone always has a best one', Find(PartyTitles(R), tkBestSong, T));
end;

procedure TPartyTitlesTest.TwoWinsInARow;
var
  T: TTitle;
begin
  // the best song is C's, so the run can be A's
  Duel(C, B, 9500, 1000);
  Duel(A, B, 7000, 5000);
  AssertFalse('one win is no run', Find(PartyTitles(R), tkStreak, T));
  Duel(C, A, 4000, 6000);
  Duel(A, B, 4000, 6000);
  AssertTrue(Find(PartyTitles(R), tkStreak, T));
  AssertTrue(T.Who = A);
  AssertEquals(2, T.Value);
end;

procedure TPartyTitlesTest.ARoundWithoutYouKeepsTheRun;
var
  T: TTitle;
begin
  Duel(A, B, 7000, 5000);
  Duel(B, C, 7000, 5000);
  Duel(A, C, 7000, 5000);
  AssertTrue(Find(PartyTitles(R), tkStreak, T));
  AssertTrue(T.Who = A);
  AssertEquals(2, T.Value);
end;

procedure TPartyTitlesTest.BetterThanUsual;
var
  T: TTitle;
begin
  A.Usual := 5000;
  B.Usual := 6000;
  Duel(A, B, 5200, 6000);
  AssertFalse('a little more is luck', Find(PartyTitles(R), tkRising, T));
  Duel(A, B, 6000, 6000);
  Duel(C, B, 9500, 6000); // the best song is C's
  AssertTrue(Find(PartyTitles(R), tkRising, T));
  AssertTrue(T.Who = A);
  AssertEquals(600, T.Value);
end;

procedure TPartyTitlesTest.EveryTitleToSomebodyElse;
var
  List: TTitles;
  T: TTitle;
begin
  // A has the best song, C the run
  Duel(A, B, 9000, 8000);
  Duel(C, B, 7000, 5000);
  Duel(C, A, 7000, 5000);
  List := PartyTitles(R);
  AssertTrue(Find(List, tkBestSong, T));
  AssertTrue(T.Who = A);
  AssertEquals(9000, T.Value);
  AssertTrue(Find(List, tkStreak, T));
  AssertTrue(T.Who = C);
end;

procedure TPartyTitlesTest.SongOfTheNightOnlyForTheBest;
var
  List: TTitles;
  T: TTitle;
begin
  // two people: A wins everything and sang the best song; B gets nothing that is not true
  Duel(A, B, 8628, 7071);
  Duel(B, A, 7071, 8628);
  List := PartyTitles(R);
  AssertTrue(Find(List, tkBestSong, T));
  AssertTrue(T.Who = A);
  AssertEquals(8628, T.Value);
  AssertFalse('the run was also A''s, one title each', Find(List, tkStreak, T));
  AssertEquals(-1, TitleOf(List, B));
  AssertEquals(1, Length(List));
end;

procedure TPartyTitlesTest.OnlySungSongsForTheSongOfTheNight;
var
  List: TTitles;
  T: TTitle;
  Rd: TRound;
  K: TRoundKind;
begin
  // points of rounds that are not a whole song for the best (stop in time, falling out,
  // guessing) never make the song of the night, as they do not count for the average
  Duel(A, B, 8100, 7000);
  for K in [rkClosest, rkHold, rkQuiz] do
  begin
    Rd := Default(TRound);
    Rd.Kind := K;
    Rd.Size := 2;
    Rd.Helper := -1;
    Rd.Who[0] := B;
    Rd.Who[1] := C;
    R.Book(Rd, R.Judge(Rd, 9900, 1000));
  end;
  List := PartyTitles(R);
  AssertTrue(Find(List, tkBestSong, T));
  AssertTrue(T.Who = A);
  AssertEquals(8100, T.Value);
end;

procedure TPartyTitlesTest.OfTwoEqualFewerStarsFirst;
var
  T: TTitle;
begin
  // both 8000 in one song; A won more
  Duel(A, C, 8000, 2000);
  Duel(B, A, 8000, 7000);
  Duel(A, C, 7000, 2000);
  AssertTrue(Find(PartyTitles(R), tkBestSong, T));
  AssertTrue(A.Stars > B.Stars);
  AssertTrue(T.Who = B);
end;

procedure TPartyTitlesTest.TakingARoundBackTakesItsTitle;
var
  T: TTitle;
begin
  Duel(B, C, 9500, 1000); // the best song is B's
  Duel(A, B, 7000, 5000);
  Duel(A, C, 7000, 5000);
  AssertTrue(Find(PartyTitles(R), tkStreak, T));
  R.Undo;
  AssertEquals(2, Length(R.History));
  AssertFalse(Find(PartyTitles(R), tkStreak, T));
end;

initialization
  RegisterTest(TPartyTitlesTest);

end.
