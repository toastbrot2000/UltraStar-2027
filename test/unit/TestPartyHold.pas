// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestPartyHold;

// The party round "Hold the line".

{$MODE Delphi}

interface

uses
  fpcunit,
  testregistry,
  UPartyHold,
  UPartyRules;

type
  THoldTest = class(TTestCase)
    published
      procedure TheLineRises;
      procedure OneBadLineIsNotTheEnd;
      procedure BadSingingFallsOut;
      procedure GoodSingingHolds;
      procedure StillInWins;
      procedure BothInThePointsCount;
      procedure FallingTogetherIsNoEnd;
      procedure NeverDoublePointsOrTwists;
  end;

implementation

procedure THoldTest.TheLineRises;
var
  H: THoldLine;
begin
  H.Start;
  AssertEquals(0, H.LineAt(10, 10, 50), 0.001);
  AssertEquals(HOLD_TOP / 2, H.LineAt(25, 10, 50), 0.001);
  AssertEquals('at three quarters it is at the top', HOLD_TOP, H.LineAt(40, 10, 50), 0.001);
  AssertEquals(HOLD_TOP, H.LineAt(50, 10, 50), 0.001);
  AssertEquals('a part without length', 0, H.LineAt(5, 10, 10), 0.001);
end;

procedure THoldTest.OneBadLineIsNotTheEnd;
var
  H: THoldLine;
begin
  H.Start;
  // "great" lines, then an awful one halfway
  H.Rated(0, 6, 14, 10, 50);
  H.Rated(0, 6, 18, 10, 50);
  H.Rated(0, 6, 22, 10, 50);
  H.Rated(0, 6, 26, 10, 50);
  AssertFalse(H.Rated(0, 0, 30, 10, 50));
  AssertFalse(H.Out[0]);
end;

procedure THoldTest.BadSingingFallsOut;
var
  H: THoldLine;
  I: integer;
begin
  H.Start;
  for I := 1 to 6 do
    H.Rated(1, 3, 10 + I * 6, 10, 50);
  AssertTrue(H.Out[1]);
  AssertFalse(H.Out[0]);
  AssertEquals(1, H.InCount);
  // once out, nothing changes it
  AssertFalse(H.Rated(1, 8, 45, 10, 50));
  AssertTrue(H.Out[1]);
end;

procedure THoldTest.FallingTogetherIsNoEnd;
var
  H: THoldLine;
  I: integer;
begin
  // a duel: both sing the same lines, both badly, rated in the same moment
  H.Start;
  for I := 1 to 6 do
  begin
    H.Rated(0, 3, 10 + I * 6, 10, 50);
    H.Rated(1, 3, 10 + I * 6, 10, 50);
  end;
  AssertEquals('nobody held it longer: both still in', 2, H.InCount);
  // a line of only one of them still puts that one out alone
  H.Rated(1, 2, 47, 10, 50);
  AssertTrue(H.Out[1]);
  AssertFalse(H.Out[0]);
end;

procedure THoldTest.GoodSingingHolds;
var
  H: THoldLine;
  I: integer;
begin
  H.Start;
  for I := 1 to 12 do
    H.Rated(0, 5, 10 + I * 3.3, 10, 50);
  AssertFalse('"good" lines hold to the end', H.Out[0]);
end;

procedure THoldTest.StillInWins;
var
  R: TPartyRules;
  X: TRound;
  J: TRoundResult;
begin
  R := TPartyRules.Create;
  try
    X := Default(TRound);
    X.Kind := rkHold;
    X.Size := 2;
    X.Held[0] := false;
    X.Held[1] := true;
    J := R.Judge(X, 6000, 2000);
    AssertEquals('fewer points but still in', 1, J.Winner);
    AssertEquals(2, J.Stars[1]);
    AssertEquals(1, J.Stars[0]);
  finally
    R.Free;
  end;
end;

procedure THoldTest.BothInThePointsCount;
var
  R: TPartyRules;
  X: TRound;
begin
  R := TPartyRules.Create;
  try
    X := Default(TRound);
    X.Kind := rkHold;
    X.Size := 2;
    X.Held[0] := true;
    X.Held[1] := true;
    AssertEquals(0, R.Judge(X, 6000, 5000).Winner);
    X.Held[0] := false;
    X.Held[1] := false;
    AssertEquals('both out at once: the points', 1, R.Judge(X, 4000, 5000).Winner);
  finally
    R.Free;
  end;
end;

procedure THoldTest.NeverDoublePointsOrTwists;
var
  R: TPartyRules;
  X: TRound;
  I: integer;
begin
  R := TPartyRules.Create;
  try
    R.Mics := 2;
    R.Add('A', pointer(1));
    R.Add('B', pointer(2));
    R.Add('C', pointer(3));
    R.Goal := 3;
    R.Forced := Ord(rkHold);
    R.ForcedTwist := -1;
    for I := 1 to 40 do
    begin
      X := R.Draw;
      AssertTrue(X.Kind = rkHold);
      AssertFalse(X.Turbo);
      AssertTrue(R.TwistFor(X, true) = twNone);
    end;
  finally
    R.Free;
  end;
end;

initialization
  RegisterTest(THoldTest);

end.
