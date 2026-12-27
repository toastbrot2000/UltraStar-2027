// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit UPartyTitles;

{*
 * Up to three titles at the end of a party, beside the stars: kind ones only.
 *
 * Each title goes to whoever did best in one thing this evening. A title is
 * only given when somebody really did it (two wins in a row, better than
 * usual, a whole song alone). Where possible every title goes to somebody
 * else; of two equally good, the one with fewer stars gets it.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UPartyRules;

type
  TTitleKind = (
    tkStreak,   // the most rounds won one after the other
    tkRising,   // the most above what this person usually gets
    tkBestSong  // the most points in one song alone at a microphone
  );

  TTitle = record
    Kind: TTitleKind;
    Who: TGuest;
    Value: integer; // rounds, points above usual, points
  end;
  TTitles = array of TTitle;

const
  MIN_STREAK = 2;
  MIN_RISE = 300;   // points of a song above usual, less is luck

function PartyTitles(Rules: TPartyRules): TTitles;
function TitleOf(const List: TTitles; G: TGuest): integer; // place in List, -1 = none

implementation

uses
  Math;

// what each guest reached in one kind of title, 0 = not given
function Score(Rules: TPartyRules; Kind: TTitleKind; G: TGuest): integer;
var
  I, K, Run: integer;
  Sang, Won: boolean;
begin
  Result := 0;
  case Kind of
    tkStreak:
      begin
        Run := 0;
        for I := 0 to High(Rules.History) do
          with Rules.History[I] do
          begin
            if Round.Kind in [rkFinal, rkTogether] then
              Continue;
            Sang := false;
            Won := false;
            for K := 0 to Round.Size - 1 do
              if (Round.Who[K] = G) and (K <> Round.Helper) then
              begin
                Sang := true;
                Won := Won or ((Res.Winner >= 0) and (SideOf(Round, K) = Res.Winner));
              end;
            // a round without this person does not break the run
            if not Sang then
              Continue;
            if Won then
              Inc(Run)
            else
              Run := 0;
            Result := Max(Result, Run);
          end;
        if Result < MIN_STREAK then
          Result := 0;
      end;
    tkRising:
      if (G.Usual > 0) and (G.Average >= 0) and (G.Average - G.Usual >= MIN_RISE) then
        Result := G.Average - G.Usual;
    tkBestSong:
      for I := 0 to High(Rules.History) do
        with Rules.History[I] do
          // the same as what counts for the average: a whole song alone at a microphone
          if (Round.Size = 2) and not (Round.Kind in [rkRace, rkClosest, rkHold, rkFinal, rkQuiz]) then
            for K := 0 to 1 do
              if Round.Who[K] = G then
                Result := Max(Result, Res.Points[K]);
  end;
end;

function TitleOf(const List: TTitles; G: TGuest): integer;
var
  I: integer;
begin
  Result := -1;
  for I := 0 to High(List) do
    if List[I].Who = G then
      Exit(I);
end;

function PartyTitles(Rules: TPartyRules): TTitles;
const
  // the song of the night first: only the real best gets it; the others then go to
  // somebody without a title, and every title is true for whoever gets it
  ORDER: array[0..2] of TTitleKind = (tkBestSong, tkStreak, tkRising);
var
  Kind: TTitleKind;
  I, K, V, Best: integer;
  Pick: TGuest;
  People: TGuests;

  // of two equally good, fewer stars first, then the order of the ranking
  function Before(A: TGuest; VA: integer; B: TGuest; VB: integer): boolean;
  begin
    if B = nil then
      Exit(true);
    if VA <> VB then
      Exit(VA > VB);
    Result := A.Stars < B.Stars;
  end;

begin
  Result := nil;
  People := Rules.Ranking;
  for K := 0 to High(ORDER) do
  begin
    Kind := ORDER[K];
    Pick := nil;
    Best := 0;
    for I := High(People) downto 0 do
    begin
      V := Score(Rules, Kind, People[I]);
      // one title for each; nobody else did it: then nobody gets it
      if (V <= 0) or (TitleOf(Result, People[I]) >= 0) then
        Continue;
      if Before(People[I], V, Pick, Best) then
      begin
        Pick := People[I];
        Best := V;
      end;
    end;
    if Pick = nil then
      Continue;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].Kind := Kind;
    Result[High(Result)].Who := Pick;
    Result[High(Result)].Value := Score(Rules, Kind, Pick);
  end;
end;

end.
