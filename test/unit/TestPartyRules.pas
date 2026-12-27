// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit TestPartyRules;

// Plays thousands of parties without any screen.

{$MODE Delphi}

interface

uses
  fpcunit,
  testregistry,
  Math,
  SysUtils,
  UPartyRules;

type
  TPartyRulesTest = class(TTestCase)
    private
      R: TPartyRules;
      procedure Guests(N: integer);
      procedure Songs(N, Artists: integer);
      procedure PlayOne;
      procedure PlayToEnd;
    protected
      procedure SetUp; override;
      procedure TearDown; override;
    published
      procedure EverybodySingsEquallyOften;
      procedure LengthIsAsAnnounced;
      procedure NobodyPlaysAgainstThemselves;
      procedure NoPairTwiceInARow;
      procedure PartyBeginsWithSomethingSpecial;
      procedure EveryKindComesBeforeOneRepeats;
      procedure KindsAreMixed;
      procedure OneMicrophone;
      procedure TwoGuestsHaveAFinalOnlyIfTied;
      procedure NobodyIsLeftOutOfTheFinal;
      procedure DrawInTheFinalIsSungAgain;
      procedure EqualStarsWinTogether;
      procedure EventsAreFairAndNotTooOften;
      procedure EverybodyInOneRound;
      procedure StarsForADuel;
      procedure StarsForTogether;
      procedure NobodySangIsNotRewarded;
      procedure TogetherGoalCanBeReached;
      procedure TogetherIsHard;
      procedure HelperGetsNothing;
      procedure LatecomerStartsLevel;
      procedure LeavingInTheMiddle;
      procedure AwayForAMomentChangesNothing;
      procedure AwayForARoundCatchesUp;
      procedure DrawingAgainKeepsTheSurprise;
      procedure EverybodyLeaves;
      procedure OffersThreeDifferentSongs;
      procedure OffersDifferentArtists;
      procedure SongsDoNotRepeatUntilAllWereSung;
      procedure DiceShowsOtherSongs;
      procedure TinyPool;
      procedure EveningWithoutInstrumentals;
      procedure KnownSongsForTheMissingLyrics;
      procedure TakingARoundBack;
      procedure PartHasTheChorus;
      procedure PartOfOddSongs;
      procedure SwapsAreFair;
      procedure RelayIsFair;
      procedure EverybodyAtOnceOnlyAtTheEnd;
      procedure TheEndChangesFromPartyToParty;
      procedure WithoutTheVoiceNeedsSongs;
      procedure TwistsAreRareAndChange;
      procedure DoublePointsOnlyAgainstEachOther;
      procedure TheVoiceStaysAwayAfterReopening;
      procedure EverybodyChoosesInTurn;
      procedure NearestToTheNumberWins;
  end;

implementation

procedure TPartyRulesTest.SetUp;
begin
  RandSeed := 2027;
  R := TPartyRules.Create;
  R.Mics := 2;
end;

procedure TPartyRulesTest.TearDown;
begin
  R.Free;
end;

procedure TPartyRulesTest.Guests(N: integer);
var
  I: integer;
begin
  R.Clear;
  for I := 1 to N do
    R.Add('Guest ' + IntToStr(I), pointer(PtrInt(I)));
end;

procedure TPartyRulesTest.Songs(N, Artists: integer);
var
  I: integer;
begin
  SetLength(R.Songs, N);
  for I := 0 to N - 1 do
  begin
    R.Songs[I].Index := I;
    R.Songs[I].Artist := 'Artist ' + IntToStr(I mod Artists);
    R.Songs[I].Year := 1960 + (I * 7) mod 60;
    R.Songs[I].Times := I mod 4;
    R.Songs[I].Used := false;
  end;
end;

procedure TPartyRulesTest.PlayOne;
var
  X: TRound;
  P: array[0..MAX_CREW-1] of integer;
  I: integer;
begin
  X := R.Draw;
  R.DrawEvent(X);
  for I := 0 to High(P) do
    P[I] := Random(100) * 100;
  R.Book(X, R.Judge(X, P));
end;

procedure TPartyRulesTest.PlayToEnd;
begin
  while R.RoundsLeft > 0 do
    PlayOne;
end;

procedure TPartyRulesTest.EverybodySingsEquallyOften;
var
  N, L, T, I, Low_, High_: integer;
begin
  for N := 2 to 14 do
    for L := 0 to 2 do
      for T := 1 to 30 do
      begin
        Guests(N);
        R.Goal := GoalFor(N, L);
        PlayToEnd;
        Low_ := MaxInt;
        High_ := 0;
        for I := 0 to High(R.Guests) do
        begin
          Low_ := Min(Low_, R.Guests[I].Turns);
          High_ := Max(High_, R.Guests[I].Turns);
        end;
        AssertEquals(Format('fewest turns, %d guests', [N]), R.Goal, Low_);
        AssertEquals(Format('most turns, %d guests', [N]), R.Goal, High_);
      end;
end;

// about, the kinds of rounds have different numbers of people
procedure TPartyRulesTest.LengthIsAsAnnounced;
var
  N, T, Said: integer;
begin
  for N := 2 to 14 do
    for T := 1 to 30 do
    begin
      Guests(N);
      R.Goal := GoalFor(N, 1);
      Said := RoundsFor(N, R.Goal);
      PlayToEnd;
      AssertTrue(Format('%d guests: %d rounds, %d announced', [N, R.Played, Said]), Abs(R.Played - Said) <= 2 + Said div 3);
    end;
end;

procedure TPartyRulesTest.NobodyPlaysAgainstThemselves;
var
  N, T, I, K: integer;
  X: TRound;
begin
  for N := 2 to 9 do
    for T := 1 to 60 do
    begin
      Guests(N);
      R.Goal := 4;
      while R.RoundsLeft > 0 do
      begin
        X := R.Draw;
        for I := 0 to X.Size - 1 do
        begin
          AssertNotNull(X.Who[I]);
          for K := 0 to I - 1 do
            AssertTrue('same person twice', X.Who[I] <> X.Who[K]);
        end;
        R.Book(X, R.Judge(X, 5000, 4000));
      end;
    end;
end;

procedure TPartyRulesTest.NoPairTwiceInARow;
var
  N, T: integer;
  X: TRound;
  A, B: TGuest;
begin
  for N := 3 to 10 do
    for T := 1 to 60 do
    begin
      Guests(N);
      R.Goal := GoalFor(N, 1);
      A := nil;
      B := nil;
      while R.RoundsLeft > 0 do
      begin
        X := R.Draw;
        if (X.Kind <> rkFinal) and (X.Size = 2) and Assigned(A) then
          AssertFalse(Format('same pair again, %d guests', [N]),
            ((X.Who[0] = A) and (X.Who[1] = B)) or ((X.Who[0] = B) and (X.Who[1] = A)));
        A := nil;
        if X.Size = 2 then
          A := X.Who[0];
        B := X.Who[1];
        R.Book(X, R.Judge(X, 5000, 4000));
      end;
    end;
end;

procedure TPartyRulesTest.PartyBeginsWithSomethingSpecial;
var
  T, N, M: integer;
  Last: TRoundKind;
  Seen: set of TRoundKind;
  X, Again: TRound;
begin
  for M := 1 to 2 do
    for N := 2 to 9 do
    begin
      Last := rkFinal;
      Seen := [];
      for T := 1 to 60 do
      begin
        Guests(N);
        R.Mics := M;
        R.Goal := GoalFor(N, 0);
        X := R.Draw;
        AssertTrue('neither a duel nor without notes', CanOpen(X.Kind, N, M) and not (X.Kind in [rkDuel, rkBlind]));
        AssertTrue('the lot', R.DrawEvent(X).Kind = evOpening);
        AssertTrue('not like the party before', X.Kind <> Last);
        Again := R.Draw;
        AssertTrue('also if it is drawn again', CanOpen(Again.Kind, N, M));
        R.Book(X, R.Judge(X, 5000, 4000));
        Last := X.Kind;
        Include(Seen, X.Kind);
        AssertTrue('only once', R.Draw.Kind <> Last);
      end;
      AssertTrue(rkTogether in Seen);
      AssertEquals(M = 2, rkRace in Seen);
      AssertEquals((M = 2) and (N >= 4), rkSwap in Seen);
      // everybody at once is kept for the end
      AssertFalse(rkPotato in Seen);
      AssertFalse(rkBoss in Seen);
      AssertTrue(rkMystery in Seen);
    end;
end;

procedure TPartyRulesTest.EveryKindComesBeforeOneRepeats;
var
  T: integer;
  Seen: set of TRoundKind;
  First: TRoundKind;
  X: TRound;
begin
  for T := 1 to 200 do
  begin
    Guests(8);
    R.Goal := 30;
    X := R.Draw;
    First := X.Kind;
    R.Book(X, R.Judge(X, 5000, 4000));
    Seen := [];
    // everybody at once only comes at the end, and nobody has songs without the voice here
    while not (([rkBlind..rkMystery, rkClosest, rkHold] - [rkBoss, rkPotato, First]) <= Seen) do
    begin
      X := R.Draw;
      // a swap needs four with the same number of turns: while they are missing the others go on
      if (X.Kind in Seen) and not (rkSwap in Seen) and (([rkBlind..rkMystery, rkClosest, rkHold] - [rkBoss, rkPotato, First]) <= Seen + [rkSwap]) then
        Break;
      AssertFalse('comes twice before the others', X.Kind in Seen);
      // the only other way out when four people do not have the same number of turns
      if X.Kind <> rkDuel then
        Include(Seen, X.Kind);
      R.Book(X, R.Judge(X, 5000, 4000));
    end;
  end;
end;

// What a party had in December 2026: three people, nearly only duels. USDX_SHOW=1 prints the table.
procedure TPartyRulesTest.KindsAreMixed;
const
  PEOPLE: array[0..5] of integer = (2, 3, 4, 5, 6, 10);
var
  N, M, L, T, All, I: integer;
  Last, K: TRoundKind;
  Count: array[TRoundKind] of integer;
  X: TRound;
  P: array[0..MAX_CREW-1] of integer;
  Line: string;
begin
  for N := 0 to High(PEOPLE) do
    for M := 1 to 2 do
      for L := 0 to 2 do
      begin
        FillChar(Count, SizeOf(Count), 0);
        All := 0;
        for T := 1 to 400 do
        begin
          Guests(PEOPLE[N]);
          R.Mics := M;
          R.Goal := GoalFor(PEOPLE[N], L);
          Last := rkFinal;
          while R.RoundsLeft > 0 do
          begin
            X := R.Draw;
            AssertFalse('twice in a row', (X.Kind = Last) and (X.Kind <> rkFinal));
            Last := X.Kind;
            if X.Last then
              AssertEquals('everybody sings in the last round', IfThen(PEOPLE[N] <= 8, PEOPLE[N], 2), X.Size)
            else if (X.Kind <> rkFinal) and (PEOPLE[N] <= 8) then
              AssertTrue('only once', (R.RoundsLeft > 1) and not R.Closed);
            for I := 0 to High(P) do
              P[I] := Random(10000);
            R.Book(X, R.Judge(X, P));
            if X.Kind = rkFinal then
              Continue;
            Inc(Count[X.Kind]);
            Inc(All);
          end;
        end;
        Line := Format('%2d people, %d mics, length %d: %4.1f rounds, %%:', [PEOPLE[N], M, L, All / 400]);
        for K := rkDuel to rkPotato do
          Line := Line + Format(' %3d', [Round(Count[K] * 100 / All)]);
        if GetEnvironmentVariable('USDX_SHOW') <> '' then
          WriteLn(Line);
        AssertTrue(Line, Count[rkDuel] / All <= 0.36);
        AssertTrue(Line, Count[rkBlind] > 0);
        AssertTrue(Line, Count[rkGaps] > 0);
        AssertTrue(Line, Count[rkTogether] > 0);
        AssertEquals(Line, (M = 2) and (PEOPLE[N] >= 4), Count[rkSwap] > 0);
        AssertEquals(Line, M = 2, Count[rkRace] > 0);
        AssertEquals(Line, PEOPLE[N] in [3..8], Count[rkBoss] > 0);
        AssertEquals(Line, PEOPLE[N] in [3..8], Count[rkPotato] > 0);
      end;
end;

procedure TPartyRulesTest.OneMicrophone;
var
  T: integer;
  X: TRound;
begin
  for T := 1 to 100 do
  begin
    Guests(6);
    R.Mics := 1;
    R.Goal := 4;
    while R.RoundsLeft > 0 do
    begin
      X := R.Draw;
      AssertFalse(X.Kind in [rkSwap, rkRace]);
      R.Book(X, R.Judge(X, 5000, 4000));
    end;
  end;
end;

procedure TPartyRulesTest.TwoGuestsHaveAFinalOnlyIfTied;
var
  T, Finals: integer;
  X: TRound;
begin
  Finals := 0;
  for T := 1 to 200 do
  begin
    Guests(2);
    R.Goal := 3;
    while R.RoundsLeft > 0 do
    begin
      X := R.Draw;
      if X.Kind = rkFinal then
      begin
        Inc(Finals);
        AssertEquals(R.Guests[0].Stars, R.Guests[1].Stars);
      end;
      R.Book(X, R.Judge(X, Random(10000), Random(10000)));
    end;
    AssertEquals('one winner', 1, Length(R.Winners));
  end;
  AssertTrue(Finals > 0);
end;

// every way three to six people can have stars
procedure TPartyRulesTest.NobodyIsLeftOutOfTheFinal;
var
  N, Code, C, I, K, Best, Times: integer;
  X: TRound;
  In_: boolean;
begin
  for N := 3 to 6 do
    for Code := 0 to Round(Power(3, N)) - 1 do
    begin
      Guests(N);
      R.Goal := 1;
      C := Code;
      for I := 0 to N - 1 do
      begin
        R.Guests[I].Turns := 1;
        R.Guests[I].Stars := 3 + C mod 3;
        R.Guests[I].Points := Random(10000);
        R.Guests[I].Count := 1;
        C := C div 3;
      end;
      R.Closed := true;
      Best := R.Ranking[0].Stars;
      Times := 0;
      for I := 0 to N - 1 do
        Inc(Times, Ord(R.Guests[I].Stars = Best));
      AssertEquals('a final only for equal stars', Ord(Times > 1), R.RoundsLeft);
      AssertEquals(Times, Length(R.Winners));
      if Times = 1 then
        Continue;
      X := R.Draw;
      AssertTrue(X.Kind = rkFinal);
      AssertEquals(Times, X.Size);
      for I := 0 to N - 1 do
      begin
        In_ := false;
        for K := 0 to X.Size - 1 do
          In_ := In_ or (X.Who[K] = R.Guests[I]);
        AssertEquals('only the stars decide', R.Guests[I].Stars = Best, In_);
      end;
    end;
end;

procedure TPartyRulesTest.DrawInTheFinalIsSungAgain;
var
  X: TRound;
  A, B: TGuest;
begin
  // three with the same number of stars
  Guests(3);
  R.Goal := 1;
  A := R.Guests[0];
  A.Turns := 1;
  R.Guests[1].Turns := 1;
  R.Guests[2].Turns := 1;
  R.Closed := true;
  X := R.Draw;
  AssertEquals(3, X.Size);
  AssertTrue('one microphone goes around', IsRelay(X));
  A := X.Who[0];
  B := X.Who[2];
  R.Book(X, R.Judge(X, [8000, 5000, 8000]));
  AssertTrue('no champion yet', R.Champion = nil);
  AssertEquals(1, R.RoundsLeft);
  AssertTrue(R.IsReplay);
  X := R.Draw;
  AssertEquals('the two best sing again', 2, X.Size);
  AssertTrue(((X.Who[0] = A) and (X.Who[1] = B)) or ((X.Who[0] = B) and (X.Who[1] = A)));
  R.Book(X, R.Judge(X, 0, 0));
  AssertTrue('nobody sang, nobody wins', R.Champion = nil);
  X := R.Draw;
  R.Book(X, R.Judge(X, 4000, 4001));
  AssertTrue('one point is enough', R.Champion = X.Who[1]);
  AssertEquals(0, R.RoundsLeft);
  AssertTrue(R.Ranking[0] = X.Who[1]);
  AssertTrue(R.Ranking[1] = X.Who[0]);
  AssertEquals(2, R.PlaceOf(R.Ranking, 1));
  AssertEquals(3, R.PlaceOf(R.Ranking, 2));
  R.Undo;
  AssertTrue(R.Champion = nil);
  AssertTrue('again', R.IsReplay);
end;

procedure TPartyRulesTest.EqualStarsWinTogether;
var
  I: integer;
begin
  Guests(4);
  R.Goal := 5;
  for I := 0 to 3 do
  begin
    R.Guests[I].Turns := 2;
    R.Guests[I].Stars := 4 + Ord((I = 1) or (I = 2));
  end;
  AssertEquals(2, Length(R.Winners));
  AssertEquals(1, R.PlaceOf(R.Ranking, 1));
  AssertEquals(3, R.PlaceOf(R.Ranking, 2));
  AssertEquals(3, R.PlaceOf(R.Ranking, 3));
end;

procedure TPartyRulesTest.EventsAreFairAndNotTooOften;
var
  N, T, I, Sum, After, Rounds, Events, Before: integer;
  X: TRound;
  E: TPartyEvent;
  Last: TEventKind;
  Seen: set of TEventKind;
begin
  Seen := [];
  Rounds := 0;
  Events := 0;
  for N := 2 to 10 do
    for T := 1 to 200 do
    begin
      Guests(N);
      R.Goal := GoalFor(N, 1);
      Last := evNone;
      while R.RoundsLeft > 0 do
      begin
        X := R.Draw;
        Sum := 0;
        for I := 0 to N - 1 do
          Inc(Sum, R.Guests[I].Stars);
        E := R.DrawEvent(X);
        After := 0;
        for I := 0 to N - 1 do
        begin
          Inc(After, R.Guests[I].Stars);
          AssertTrue(R.Guests[I].Stars >= 0);
        end;
        Inc(Rounds);
        if E.Kind <> evNone then
          Inc(Events);
        Include(Seen, E.Kind);
        AssertEquals('the lot only before the first round', R.Played = 0, E.Kind = evOpening);
        AssertFalse('not in the final', (E.Kind <> evNone) and (X.Kind = rkFinal));
        if (E.Kind <> evNone) and (E.Kind <> evDouble) then
          AssertTrue('the same twice', E.Kind <> Last);
        AssertEquals('double', E.Kind = evDouble, X.Twice);
        AssertEquals(Sum + Ord(E.Kind = evGift), After);
        if E.Kind = evSteal then
          for I := 0 to N - 1 do
          begin
            Before := R.Guests[I].Stars + Ord(R.Guests[I] = E.Robbed) - Ord(R.Guests[I] = E.Lucky);
            AssertTrue('only from the first one', (R.Guests[I] = E.Robbed) or (Before < E.Robbed.Stars + 1));
            AssertTrue('only for the last one', (R.Guests[I] = E.Lucky) or (Before > E.Lucky.Stars - 1));
          end;
        if E.Kind <> evNone then
          Last := E.Kind;
        R.Book(X, R.Judge(X, [Random(10000), Random(10000), Random(10000), Random(10000), Random(10000), Random(10000), Random(10000), Random(10000)]));
      end;
    end;
  AssertTrue('all of them happen', Seen = [evNone..evOpening]);
  if GetEnvironmentVariable('USDX_SHOW') <> '' then
    WriteLn(Format('an event before %d %% of the rounds', [Round(Events * 100 / Rounds)]));
  AssertTrue(Events / Rounds > 0.3);
  AssertTrue(Events / Rounds < 0.7);
end;

procedure TPartyRulesTest.EverybodyInOneRound;
var
  N, I, T: integer;
  X: TRound;
  J: TRoundResult;
begin
  for T := 1 to 20 do
    for N := 3 to 8 do
    begin
      Guests(N);
      R.Goal := 9;
      PlayOne;
      R.Forced := Ord(rkBoss);
      X := R.Draw;
      AssertEquals(N, X.Size);
      for I := 1 to N - 1 do
        AssertTrue('the leader is alone', X.Who[0].Stars >= X.Who[I].Stars);
      J := R.Judge(X, 3000, 6000);
      AssertEquals(1, J.Stars[SideOf(X, 0)]);
      for I := 1 to N - 1 do
        AssertEquals(2, J.Stars[SideOf(X, I)]);
      R.Forced := Ord(rkPotato);
      X := R.Draw;
      AssertEquals(N, X.Size);
      X.Twice := true;
      J := R.Judge(X, [7000, 7000, 6900, 0, 0, 0, 0, 0]);
      AssertEquals('equal at the top', -1, J.Winner);
      AssertEquals(4, J.Stars[0]);
      AssertEquals(4, J.Stars[1]);
      AssertEquals(2, J.Stars[2]);
      R.Forced := -1;
    end;
end;

procedure TPartyRulesTest.StarsForADuel;
var
  X: TRound;
  J: TRoundResult;
begin
  Guests(3);
  R.Goal := 2;
  R.Forced := Ord(rkDuel);
  X := R.Draw;
  J := R.Judge(X, 6000, 5000);
  AssertEquals(0, J.Winner);
  AssertEquals(2, J.Stars[0]);
  AssertEquals(1, J.Stars[1]);
  J := R.Judge(X, 5000, 5099);
  AssertEquals('nearly the same is a draw', -1, J.Winner);
  AssertEquals(2, J.Stars[0]);
  AssertEquals(2, J.Stars[1]);
  J := R.Judge(X, 5000, 5100);
  AssertEquals(1, J.Winner);
end;

procedure TPartyRulesTest.StarsForTogether;
var
  X: TRound;
  J: TRoundResult;
begin
  Guests(2);
  X := Default(TRound);
  X.Kind := rkTogether;
  X.Size := 2;
  X.Helper := -1;
  X.Target := 8000;
  X.Who[0] := R.Guests[0];
  X.Who[1] := R.Guests[1];
  J := R.Judge(X, 7000, 1000);
  AssertTrue(J.Made);
  AssertEquals(2, J.Stars[0]);
  AssertEquals(2, J.Stars[1]);
  J := R.Judge(X, 4000, 3999);
  AssertFalse(J.Made);
  AssertEquals(1, J.Stars[0]);
  AssertEquals(1, J.Stars[1]);
end;

procedure TPartyRulesTest.NobodySangIsNotRewarded;
var
  J: TRoundResult;
begin
  Guests(2);
  R.Goal := 2;
  J := R.Judge(R.Draw, 0, 0);
  AssertEquals(1, J.Stars[0]);
  AssertEquals(1, J.Stars[1]);
end;

procedure TPartyRulesTest.TogetherGoalCanBeReached;
var
  T: integer;
  X: TRound;
begin
  for T := 1 to 50 do
  begin
    Guests(4);
    R.Goal := 10;
    while R.RoundsLeft > 0 do
    begin
      X := R.Draw;
      if X.Kind = rkTogether then
      begin
        AssertTrue(X.Target >= 12500);
        AssertTrue(X.Target <= 18500);
        AssertFalse('no double points on the way', X.Turbo);
        AssertEquals(0, X.Target mod 500);
      end;
      R.Book(X, R.Judge(X, Random(10001), Random(10001)));
    end;
  end;
end;

// In December 2026 two people made 8.500 together without trying. What they usually get counts now.
procedure TPartyRulesTest.TogetherIsHard;
var
  X: TRound;
begin
  Guests(2);
  R.Goal := 3;
  R.Forced := Ord(rkTogether);
  X := R.Draw;
  AssertEquals('nobody is known', 14000, X.Target);
  R.Guests[0].Usual := 8200;
  R.Guests[1].Usual := 6700;
  AssertEquals(15500, R.Draw.Target);
  R.Guests[0].Usual := 6100;
  AssertEquals(13500, R.Draw.Target);
  // a good party evening counts as much as the past
  R.Guests[0].Points := 9000;
  R.Guests[0].Count := 1;
  AssertEquals(15000, R.Draw.Target);
  // the best and the weakest still need more than both usually get, but not everything
  R.Guests[0].Count := 0;
  R.Guests[0].Usual := 9900;
  R.Guests[1].Usual := 9900;
  AssertEquals(18500, R.Draw.Target);
  R.Guests[0].Usual := 3000;
  R.Guests[1].Usual := 3000;
  AssertEquals(12500, R.Draw.Target);
  R.Forced := Ord(rkRace);
  AssertEquals('a race ends before the part does', 2000, R.Draw.Target);
end;

procedure TPartyRulesTest.HelperGetsNothing;
var
  X: TRound;
  Stars, Turns: integer;
begin
  // somebody came late
  Guests(4);
  R.Goal := 1;
  R.Guests[0].Turns := 1;
  PlayOne;
  X := R.Draw;
  AssertTrue('somebody has to fill up', X.Helper >= 0);
  Stars := X.Who[X.Helper].Stars;
  Turns := X.Who[X.Helper].Turns;
  R.Book(X, R.Judge(X, 9000, 9000));
  AssertEquals(Stars, X.Who[X.Helper].Stars);
  AssertEquals(Turns, X.Who[X.Helper].Turns);
end;

procedure TPartyRulesTest.LatecomerStartsLevel;
var
  I: integer;
  G: TGuest;
begin
  Guests(4);
  R.Goal := 6;
  for I := 1 to 6 do
    PlayOne;
  G := R.Add('Late', nil);
  R.Come(G);
  AssertTrue(G.Turns >= 2);
  AssertTrue(G.Stars >= 2);
  PlayToEnd;
  AssertEquals(6, G.Turns);
end;

procedure TPartyRulesTest.LeavingInTheMiddle;
var
  T, I: integer;
  X: TRound;
begin
  for T := 1 to 100 do
  begin
    Guests(5);
    R.Goal := 4;
    for I := 1 to 4 do
      PlayOne;
    R.Guests[T mod 5].Here := false;
    while R.RoundsLeft > 0 do
    begin
      X := R.Draw;
      for I := 0 to X.Size - 1 do
        AssertTrue('sings although gone', X.Who[I].Here);
      R.Book(X, R.Judge(X, Random(10000), Random(10000)));
    end;
    AssertEquals('still in the ranking', 5, Length(R.Ranking));
  end;
end;

procedure TPartyRulesTest.AwayForAMomentChangesNothing;
var
  I, T, S, Rounds: integer;
begin
  Guests(5);
  R.Goal := 4;
  for I := 1 to 4 do
    PlayOne;
  Rounds := R.RoundsLeft;
  for I := 0 to High(R.Guests) do
  begin
    T := R.Guests[I].Turns;
    S := R.Guests[I].Stars;
    R.Leave(R.Guests[I]);
    AssertFalse('gone', R.Guests[I].Here);
    R.Come(R.Guests[I]);
    AssertTrue('back', R.Guests[I].Here);
    AssertEquals('turns', T, R.Guests[I].Turns);
    AssertEquals('stars', S, R.Guests[I].Stars);
  end;
  AssertEquals('rounds left', Rounds, R.RoundsLeft);
end;

procedure TPartyRulesTest.AwayForARoundCatchesUp;
var
  I, Least: integer;
begin
  Guests(5);
  R.Goal := 6;
  R.Leave(R.Guests[0]);
  for I := 1 to 6 do
    PlayOne;
  R.Come(R.Guests[0]);
  Least := MaxInt;
  for I := 1 to High(R.Guests) do
    Least := Min(Least, R.Guests[I].Turns);
  AssertTrue('they sang in between', Least > 0);
  AssertEquals('level with the others', Least, R.Guests[0].Turns);
end;

// a surprise that was drawn but not sung is still to come
procedure TPartyRulesTest.DrawingAgainKeepsTheSurprise;
var
  I: integer;
  X: TRound;
  Last: TRoundKind;
  Seen: set of TRoundKind;
begin
  Guests(6);
  R.Goal := 40;
  PlayOne;
  Last := rkFinal;
  for I := 1 to 60 do
  begin
    X := R.Draw;
    AssertFalse('something else', X.Kind = Last);
    Last := X.Kind;
  end;
  Seen := [];
  for I := 1 to 6 do
  begin
    X := R.Draw;
    AssertFalse('comes twice before the others', X.Kind in Seen);
    Include(Seen, X.Kind);
    R.Book(X, R.Judge(X, 5000, 4000));
  end;
end;

procedure TPartyRulesTest.EverybodyLeaves;
var
  I: integer;
begin
  Guests(3);
  R.Goal := 3;
  PlayOne;
  for I := 0 to 2 do
  begin
    R.Guests[I].Here := false;
    R.RoundsLeft;
    R.Ranking;
  end;
  AssertEquals(0, R.RoundsLeft);
  AssertEquals('nobody to draw', -1, R.Draw.Helper);
end;

procedure TPartyRulesTest.OffersThreeDifferentSongs;
var
  T: integer;
  O: TOffer;
begin
  Guests(2);
  Songs(40, 40);
  for T := 1 to 500 do
  begin
    O := R.Offer(nil, false);
    AssertEquals(3, Length(O));
    AssertTrue((O[0] <> O[1]) and (O[0] <> O[2]) and (O[1] <> O[2]));
  end;
end;

procedure TPartyRulesTest.OffersDifferentArtists;
var
  T: integer;
  O: TOffer;
begin
  Guests(2);
  Songs(30, 4);
  for T := 1 to 500 do
  begin
    O := R.Offer(nil, false);
    AssertTrue((R.Songs[O[0]].Artist <> R.Songs[O[1]].Artist) and (R.Songs[O[0]].Artist <> R.Songs[O[2]].Artist) and
      (R.Songs[O[1]].Artist <> R.Songs[O[2]].Artist));
  end;
end;

procedure TPartyRulesTest.SongsDoNotRepeatUntilAllWereSung;
var
  T, I, N: integer;
  O: TOffer;
begin
  Guests(2);
  Songs(12, 12);
  // the last two of a pool may stay, three have to be offered
  for T := 1 to 10 do
  begin
    O := R.Offer(nil, false);
    for I := 0 to 2 do
      AssertFalse('sung already', R.Songs[O[I]].Used);
    R.Songs[O[Random(3)]].Used := true;
  end;
  N := 0;
  for I := 0 to High(R.Songs) do
    Inc(N, Ord(R.Songs[I].Used));
  AssertEquals(10, N);
  AssertEquals('starts again', 3, Length(R.Offer(nil, false)));
end;

procedure TPartyRulesTest.DiceShowsOtherSongs;
var
  T, I, K: integer;
  O, Again: TOffer;
begin
  Guests(2);
  Songs(20, 20);
  for T := 1 to 300 do
  begin
    O := R.Offer(nil, false);
    Again := R.Offer(O, false);
    AssertEquals(3, Length(Again));
    for I := 0 to 2 do
      for K := 0 to 2 do
        AssertTrue('same song after the dice', O[I] <> Again[K]);
  end;
end;

procedure TPartyRulesTest.TinyPool;
var
  N, T: integer;
  O: TOffer;
begin
  Guests(2);
  for N := 0 to 5 do
  begin
    Songs(N, 1);
    for T := 1 to 50 do
    begin
      O := R.Offer(O, T mod 2 = 0);
      AssertEquals(Min(3, N), Length(O));
      if N > 0 then
        R.Songs[O[0]].Used := true;
    end;
  end;
end;

// A new player: the three free songs of the setup and no track without the voice. Nothing may be
// offered that cannot happen, and the song sung last does not come right back.
procedure TPartyRulesTest.EveningWithoutInstrumentals;
var
  People, Lib, Mic, T, I, Kinds: integer;
  X: TRound;
  O: TOffer;
  Seen: set of TRoundKind;
  Last, Tw: integer;
  K: TRoundKind;
begin
  for People := 2 to 8 do
    for Lib := 0 to 1 do
      for Mic := 1 to 2 do
        for T := 1 to 20 do
        begin
          Guests(People);
          R.Mics := Mic;
          if Lib = 0 then
            Songs(3, 3)
          else
            Songs(60, 25);
          R.Goal := 2;
          Seen := [];
          Last := -1;
          O := nil;
          while R.RoundsLeft > 0 do
          begin
            X := R.Draw;
            R.DrawEvent(X);
            AssertFalse('no round without the voice', X.Kind = rkBare);
            Include(Seen, X.Kind);
            O := R.Offer(nil, X.Kind = rkGaps, X.Kind = rkBare);
            AssertTrue('something to choose', Length(O) >= 1);
            for I := 0 to High(O) do
              AssertFalse('not the song of the round before', R.Songs[O[I]].Index = Last);
            Tw := Ord(R.TwistFor(X, false));
            AssertTrue('only double points', TTwist(Tw) in [twNone, twTurbo]);
            AssertEquals('double points only when the round has them', X.Turbo, TTwist(Tw) = twTurbo);
            R.Sung(O[0]);
            Last := R.Songs[O[0]].Index;
            R.Book(X, R.Judge(X, 5000, 4000));
          end;
          Kinds := 0;
          for K := Low(TRoundKind) to High(TRoundKind) do
            Inc(Kinds, Ord(K in Seen));
          AssertTrue(Format('%d people: kinds', [People]), Kinds >= Min(4, R.Played - 1));
        end;
end;

procedure TPartyRulesTest.KnownSongsForTheMissingLyrics;
var
  T, I: integer;
  O: TOffer;
begin
  Guests(2);
  Songs(40, 40);
  for T := 1 to 300 do
  begin
    O := R.Offer(nil, true);
    for I := 0 to 2 do
      AssertTrue('nobody knows this one', R.Songs[O[I]].Times >= 2);
  end;
  // not enough known songs: others are better than nothing
  for I := 0 to High(R.Songs) do
    R.Songs[I].Times := 0;
  AssertEquals(3, Length(R.Offer(nil, true)));
end;

procedure TPartyRulesTest.TakingARoundBack;
var
  T, I, Rounds: integer;
  X: TRound;
  Stars, Turns, Average: array[0..4] of integer;
begin
  for T := 1 to 50 do
  begin
    Guests(5);
    R.Goal := 2;
    while R.RoundsLeft > 0 do
    begin
      for I := 0 to 4 do
      begin
        Stars[I] := R.Guests[I].Stars;
        Turns[I] := R.Guests[I].Turns;
        Average[I] := R.Guests[I].Average;
      end;
      Rounds := R.RoundsLeft;
      X := R.Draw;
      R.Book(X, R.Judge(X, Random(10000), Random(10000)));
      R.Undo;
      R.Undo; // only one round can be taken back
      for I := 0 to 4 do
      begin
        AssertEquals(Stars[I], R.Guests[I].Stars);
        AssertEquals(Turns[I], R.Guests[I].Turns);
        AssertEquals(Average[I], R.Guests[I].Average);
      end;
      AssertEquals(Rounds, R.RoundsLeft);
      AssertTrue(R.Champion = nil);
      R.Book(X, R.Judge(X, Random(10000), Random(10000)));
    end;
  end;
end;

function Song(Start, LineLength, Pause: real; Lines: integer): TLineTimes;
var
  I: integer;
begin
  SetLength(Result, Lines);
  for I := 0 to Lines - 1 do
  begin
    Result[I].Start := Start + I * (LineLength + Pause);
    Result[I].Stop := Result[I].Start + LineLength;
  end;
end;

procedure TPartyRulesTest.PartHasTheChorus;
var
  L: TLineTimes;
  Chorus, A, B: integer;
  Long: real;
begin
  L := Song(12, 3, 1, 50); // 12 s to 211 s
  for Chorus := 13 to 180 do
  begin
    AssertTrue(ChoosePart(L, Chorus, A, B));
    Long := L[B].Stop - L[A].Start;
    AssertTrue(Format('chorus at %d: %.0f s long', [Chorus, Long]), (Long >= 59) and (Long <= 120));
    AssertTrue(Format('chorus at %d: part %.0f to %.0f', [Chorus, L[A].Start, L[B].Stop]),
      (L[A].Start <= Chorus) and (L[B].Stop >= Min(Chorus + 20, 210)));
    if Chorus < 90 then
      AssertEquals('from the beginning', 0, A);
  end;
end;

procedure TPartyRulesTest.PartOfOddSongs;
var
  A, B: integer;
  L: TLineTimes;
begin
  AssertFalse('empty', ChoosePart(nil, 10, A, B));
  AssertFalse('three lines', ChoosePart(Song(5, 3, 1, 3), 10, A, B));
  AssertFalse('ten seconds', ChoosePart(Song(5, 2, 0.5, 4), 10, A, B));
  AssertTrue('short song', ChoosePart(Song(5, 3, 1, 8), 0, A, B));
  AssertEquals(0, A);
  AssertEquals(7, B);
  AssertTrue('preview after the end', ChoosePart(Song(5, 3, 1, 40), 999, A, B));
  AssertEquals(0, A);
  // nobody sings for two minutes, then the chorus
  L := Song(5, 3, 1, 4);
  SetLength(L, 20);
  for B := 4 to 19 do
  begin
    L[B].Start := 150 + (B - 4) * 4;
    L[B].Stop := L[B].Start + 3;
  end;
  AssertTrue('long solo', ChoosePart(L, 150, A, B));
  AssertTrue(L[A].Start >= 75);
  AssertTrue(L[B].Stop >= 175);
end;

procedure TPartyRulesTest.SwapsAreFair;
var
  L: TLineTimes;
  N, I, K: integer;
  T: TTimes;
  Before, Part, Long: real;
begin
  for N := 10 to 30 do
  begin
    L := Song(8, 3, 1, N);
    L[N div 2].Start := L[N div 2].Start + 0.5; // a pause to find
    T := SwapTimes(L, 0, N - 1);
    AssertTrue('one or three swaps', (Length(T) = 1) or (Length(T) = 3));
    Long := L[N - 1].Stop - L[0].Start;
    Before := L[0].Start;
    for I := 0 to High(T) do
    begin
      Part := T[I] - Before;
      AssertTrue(Format('%d lines, part %d: %.0f of %.0f s', [N, I, Part, Long]), Part > Long / (Length(T) + 1) * 0.5);
      Before := T[I];
      // never in the middle of a line
      for K := 0 to N - 1 do
        AssertFalse((T[I] > L[K].Start + 0.01) and (T[I] < L[K].Stop - 0.01));
    end;
    AssertTrue(L[N - 1].Stop - Before > Long / (Length(T) + 1) * 0.5);
  end;
end;

procedure TPartyRulesTest.RelayIsFair;
var
  L: TLineTimes;
  N, P, I, K: integer;
  T: TTimes;
  Before, Part, Long: real;
begin
  for N := 8 to 40 do
    for P := 3 to 8 do
    begin
      L := Song(8, 3, 1, N);
      T := RelayTimes(L, 0, N - 1, P);
      if T = nil then
        Continue;
      AssertEquals('everybody equally often', 0, (Length(T) + 1) mod P);
      Long := L[N - 1].Stop - L[0].Start;
      Before := L[0].Start;
      for I := 0 to High(T) do
      begin
        Part := T[I] - Before;
        AssertTrue(Format('%d lines, %d people, part %d: %.0f of %.0f s', [N, P, I, Part, Long]), (Part > 2.5) and (Part < Long / (Length(T) + 1) + 5));
        Before := T[I];
        for K := 0 to N - 1 do
          AssertFalse('in the middle of a line', (T[I] > L[K].Start + 0.01) and (T[I] < L[K].Stop - 0.01));
      end;
    end;
end;

// Hot potato came at the end of nearly every party in December 2026, and in the middle as well.
procedure TPartyRulesTest.EverybodyAtOnceOnlyAtTheEnd;
var
  N, T, L, AllIn: integer;
  X: TRound;
  Before: TRoundKind;
begin
  for N := 3 to MAX_CREW do
    for L := 0 to 2 do
      for T := 1 to 20 do
      begin
        Guests(N);
        R.Goal := GoalFor(N, L);
        AllIn := 0;
        Before := rkFinal;
        while R.RoundsLeft > 0 do
        begin
          X := R.Draw;
          if (X.Kind in [rkBoss, rkPotato]) and (R.Played > 0) then
          begin
            Inc(AllIn);
            AssertTrue('only as the last round', X.Last);
            AssertFalse(Format('not twice in a row: %d people, length %d, round %d, %d turns left, size %d', [N, L, R.Played, 0, X.Size]), Before in [rkBoss, rkPotato]);
          end;
          Before := X.Kind;
          R.Book(X, R.Judge(X, 5000, 4000));
        end;
        AssertTrue('at most once at the end', AllIn <= 1);
      end;
end;

procedure TPartyRulesTest.TheEndChangesFromPartyToParty;
var
  T: integer;
  Line: string;
  X: TRound;
  Last, Now_: TRoundKind;
begin
  Last := rkFinal;
  for T := 1 to 12 do
  begin
    Guests(4);
    R.Goal := GoalFor(4, 0);
    Now_ := rkFinal;
    Line := '';
    while R.RoundsLeft > 0 do
    begin
      X := R.Draw;
      Line := Line + ' ' + IntToStr(Ord(X.Kind)) + Copy('L', 1, Ord(X.Last));
      if X.Last and (X.Kind in [rkBoss, rkPotato]) then
        Now_ := X.Kind;
      R.Book(X, R.Judge(X, 5000, 4000));
    end;
    AssertTrue('a round for everybody at the end', Now_ <> rkFinal);
    AssertFalse('not the same as last time:' + Line, Now_ = Last);
    Last := Now_;
  end;
end;

procedure TPartyRulesTest.WithoutTheVoiceNeedsSongs;
var
  I, T: integer;
  X: TRound;
  O: TOffer;
begin
  // two songs are not enough for a round
  for T := 1 to 10 do
  begin
    Guests(2);
    Songs(40, 20);
    R.Songs[3].Bare := true;
    R.Songs[9].Bare := true;
    R.Goal := 30;
    for I := 1 to 20 do
    begin
      X := R.Draw;
      AssertFalse('no round without the voice', X.Kind = rkBare);
      R.Book(X, R.Judge(X, 5000, 4000));
    end;
  end;
  // with enough of them it comes, and offers only those
  Guests(2);
  Songs(40, 20);
  for I := 0 to 11 do
    R.Songs[I * 3].Bare := true;
  R.Goal := 30;
  R.Forced := Ord(rkBare);
  PlayOne;
  X := R.Draw;
  AssertTrue(X.Kind = rkBare);
  O := R.Offer(nil, false, true);
  AssertEquals(3, Length(O));
  for I := 0 to High(O) do
    AssertTrue('has a track without the voice', R.Songs[O[I]].Bare);
end;

procedure TPartyRulesTest.TwistsAreRareAndChange;
var
  I, Any: integer;
  X: TRound;
  Last: TTwist;
begin
  Guests(3);
  R.Goal := 200;
  X := R.Draw;
  AssertTrue('not in the first round', R.TwistFor(X, true) in [twNone, twTurbo]);
  R.Book(X, R.Judge(X, 5000, 4000));
  Any := 0;
  Last := twNone;
  for I := 1 to 300 do
  begin
    X := R.Draw;
    X.Twist := R.TwistFor(X, true);
    AssertTrue('turbo is a twist of its own', X.Turbo = (X.Twist = twTurbo));
    AssertFalse('none without a track without the voice', (R.TwistFor(X, false) <> twNone) and not X.Turbo);
    if X.Twist <> twNone then
    begin
      Inc(Any);
      AssertFalse('never the same twice in a row', X.Twist = Last);
      Last := X.Twist;
    end;
    if X.Kind in [rkFinal, rkBare, rkSwap, rkPotato] then
      AssertTrue('only where everybody sees the words', X.Twist in [twNone, twTurbo]);
    if X.Kind in [rkBlind, rkGaps] then
      AssertFalse('words are hidden already', X.Twist = twBlackout);
    R.Book(X, R.Judge(X, 5000, 4000));
  end;
  AssertTrue('sometimes', Any > 60);
  AssertTrue('not always', Any < 260);
end;

// Double points in a round that two people sing together only make the goal easier.
procedure TPartyRulesTest.DoublePointsOnlyAgainstEachOther;
var
  N, T: integer;
  X: TRound;
begin
  AssertFalse(Competitive(rkTogether));
  for N := 2 to 6 do
    for T := 1 to 20 do
    begin
      Guests(N);
      R.Goal := GoalFor(N, 2);
      while R.RoundsLeft > 0 do
      begin
        X := R.Draw;
        if X.Turbo then
          AssertTrue('double points only against each other', Competitive(X.Kind));
        R.Book(X, R.Judge(X, 5000, 4000));
      end;
    end;
end;

// "Ohne Original" on 25 Dec: the song was opened again and the voice came back for the whole round
procedure TPartyRulesTest.TheVoiceStaysAwayAfterReopening;
var
  Own: single;
begin
  // the first frame: the start value
  AssertEquals(0, NextShare(-1, 0, 0, 0.1), 0.0001);
  AssertEquals(1, NextShare(-1, 1, 1, 0.1), 0.0001);
  // nothing to change, but what is heard was set back to the setting: set it again
  Own := NextShare(0, 0, 0, 0.1);
  AssertEquals(0, Own, 0.0001);
  AssertTrue('reopened', ShareLost(Own, 1.0));
  AssertFalse('as wanted', ShareLost(Own, 0.0));
  // fading: one step at a time, never beyond the target or out of 0..1
  AssertEquals(0.9, NextShare(1, 0, 1, 0.1), 0.0001);
  AssertEquals(0, NextShare(0.05, 0, 1, 0.1), 0.0001);
  AssertEquals(1, NextShare(0.98, 1.5, 1, 0.1), 0.0001);
end;

// "always the same person chooses the song" on 25 Dec: it was whoever had the fewest stars
procedure TPartyRulesTest.EverybodyChoosesInTurn;
var
  N, T, I, J, Low_, High_, Spread, SpreadOld, Parties: integer;
  X: TRound;
  P: array[0..MAX_CREW-1] of integer;
  G, Old, Before: TGuest;
  Sings: boolean;
  OldChose: array of integer;
begin
  Spread := 0;
  SpreadOld := 0;
  Parties := 0;
  for N := 2 to 8 do
    for T := 1 to 40 do
    begin
      Guests(N);
      R.Goal := GoalFor(N, T mod 3);
      SetLength(OldChose, N);
      for I := 0 to N - 1 do
        OldChose[I] := 0;
      Before := nil;
      while R.RoundsLeft > 0 do
      begin
        X := R.Draw;
        R.DrawEvent(X);
        G := R.Chooser(X);
        AssertTrue('the same while the round is shown', G = R.Chooser(X));
        Sings := false;
        for I := 0 to X.Size - 1 do
          Sings := Sings or (X.Who[I] = G);
        AssertTrue(Format('only somebody who sings chooses, kind %d', [Ord(X.Kind)]), Sings);
        // not twice in a row while somebody else in the round has chosen less or as often
        if G = Before then
          for I := 0 to X.Size - 1 do
            if X.Who[I] <> G then
              AssertTrue(Format('twice in a row, %d guests', [N]), X.Who[I].Chose > G.Chose);
        Before := G;
        // the rule before: whoever of the round has the fewest stars, the first of equal ones
        Old := X.Who[0];
        for I := 1 to X.Size - 1 do
          if X.Who[I].Stars < Old.Stars then
            Old := X.Who[I];
        for I := 0 to High(R.Guests) do
          if R.Guests[I] = Old then
            Inc(OldChose[I]);
        for I := 0 to High(P) do
          P[I] := Random(100) * 100;
        R.Book(X, R.Judge(X, P));
      end;
      Low_ := MaxInt;
      High_ := 0;
      for I := 0 to High(R.Guests) do
      begin
        Low_ := Min(Low_, R.Guests[I].Chose);
        High_ := Max(High_, R.Guests[I].Chose);
      end;
      Inc(Spread, High_ - Low_);
      Low_ := MaxInt;
      High_ := 0;
      for J := 0 to N - 1 do
      begin
        Low_ := Min(Low_, OldChose[J]);
        High_ := Max(High_, OldChose[J]);
      end;
      Inc(SpreadOld, High_ - Low_);
      Inc(Parties);
    end;
  WriteLn(Format('choosing: most minus fewest choices in a party, on average %.2f now, %.2f with the rule before',
    [Spread / Parties, SpreadOld / Parties]));
  AssertTrue('fairer than before', 2 * Spread < SpreadOld);
end;

procedure TPartyRulesTest.NearestToTheNumberWins;
var
  X: TRound;
  J: TRoundResult;
  I: integer;
begin
  Guests(3);
  R.Goal := 2;
  R.Forced := Ord(rkClosest);
  for I := 1 to 50 do
  begin
    X := R.Draw;
    AssertTrue(X.Kind = rkClosest);
    AssertTrue('a number to stop at', (X.Target >= 1500) and (X.Target <= 5000));
    AssertTrue('not a round one', X.Target mod 500 <> 0);
    AssertFalse('no double points against a number', X.Turbo);
  end;
  // very good singers: still at most 5000
  for I := 0 to High(R.Guests) do
    R.Guests[I].Usual := 10000;
  for I := 1 to 50 do
  begin
    X := R.Draw;
    AssertTrue('at most 5000 for the best too', (X.Target >= 1500) and (X.Target <= 5000));
    AssertTrue(X.Target mod 500 <> 0);
  end;
  X.Target := 3070;
  J := R.Judge(X, 2900, 3400);
  AssertEquals('below but nearer', 0, J.Winner);
  J := R.Judge(X, 4000, 3300);
  AssertEquals('past it, but less so', 1, J.Winner);
  AssertEquals(2, J.Stars[1]);
  AssertEquals(1, J.Stars[0]);
  J := R.Judge(X, 3020, 3110);
  AssertEquals('nearly the same is a draw', -1, J.Winner);
  AssertEquals(2, J.Stars[0]);
  AssertEquals(2, J.Stars[1]);
  // the low points of this round do not lower what somebody usually gets
  R.Book(X, R.Judge(X, 3000, 2000));
  AssertEquals(-1, X.Who[0].Average);
end;

initialization
  RegisterTest(TPartyRulesTest);

end.
