// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *}

unit UPartyRules;

{*
 * Who sings next, what kind of round it is, which songs are offered and who
 * gets how many stars. Knows nothing about screens, files or profiles, so
 * that the tests can play thousands of parties.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TRoundKind = (
    rkDuel,     // who sings better
    rkBlind,    // without notes
    rkGaps,     // every second line of the lyrics is missing
    rkTogether, // both have to reach a number of points as a team
    rkSwap,     // four people, two microphones, hand them over
    rkRace,     // who is first at a number of points
    rkBoss,     // whoever leads against all others
    rkPotato,   // everybody, one microphone goes around
    rkMystery,  // a duel, the songs are hidden until it begins
    rkBare,     // a duel without the voice of the record, only songs that have a track without it
    rkClosest,  // whoever ends nearest to a number wins: stop singing in time
    rkHold,     // a line rises; below it you are out, the last one in wins
    rkFinal,    // those who have the most stars, if there are several
    rkQuiz      // guess the song: everybody in two sides, nobody sings, once per party (UPartyQuiz)
  );

  // what may happen in the middle of a song, without warning
  TTwist = (
    twNone,
    twTurbo,    // double points for a while
    twDropOut,  // the voice of the record goes away for the rest of the part
    twBackup,   // the voice of the record gets quieter for good lines and louder for bad ones
    twBlackout  // a few lines without words and without the voice of the record
  );

  TGuest = class
    public
      Name: UTF8String;
      Tag: pointer;           // the profile
      Here: boolean;
      Gone: integer;          // how many rounds were played when the person left, -1 = never left
      Turns: integer;
      Stars: integer;
      Points, Count: integer; // of all songs sung alone at a microphone
      Usual: integer;         // points of a song before the party, -1 = not known
      Chose: integer;         // how often this person picked the song
      ChoseAt: integer;       // the round of the last pick, -1 = never
      constructor Create(const AName: UTF8String; ATag: pointer);
      function Average: integer; // points of a song, -1 = has not sung yet
      function Expected: integer; // what this person gets in a song, also before singing
  end;
  TGuests = array of TGuest;
  TCrew = array[0..7] of TGuest;

  TEventKind = (evNone, evDouble, evSteal, evGift, evOpening);

  // what happens before a round
  TPartyEvent = record
    Kind: TEventKind;
    Robbed, Lucky: TGuest; // a star goes from one to the other
  end;

  // Who[0] and Who[1] start at microphone 1 and 2. In a swap Who[2] takes over from Who[0], Who[3] from Who[1].
  // Against the leader Who[0] is alone, all others share microphone 2. In a relay one microphone goes around.
  TRound = record
    Kind: TRoundKind;
    Who: TCrew;
    Size: integer;
    Target: integer; // points to reach
    Helper: integer; // only fills up, gets no stars; -1 = nobody
    Twice: boolean;  // twice as many stars
    Last: boolean;   // after it somebody has won, or those with equal stars sing the final
    Turbo: boolean;  // a part of the song has double points
    Extra: boolean;  // nobody's turn, everybody sings
    Twist: TTwist;   // chosen with the song, see TPartyRules.TwistFor
    Held: array[0..1] of boolean; // hold the line: still in at the end
  end;

  TRoundResult = record
    Points: array[0..7] of integer; // of every side, see SideOf
    Stars: array[0..7] of integer;  // for everybody on this side
    Winner: integer;                // the side, -1 = draw or together
    Made: boolean;                  // together: reached
  end;

  // a song that may be offered
  TPartySong = record
    Index: integer;
    Artist: UTF8String;
    Year: integer;
    Times: integer; // how often it was sung on this computer
    Used: boolean;
    Bare: boolean;  // has a track without the voice
  end;

  TOffer = array of integer; // places in Songs

  // when the lines of a song are sung, in seconds
  TLineTime = record
    Start, Stop: real;
  end;
  TLineTimes = array of TLineTime;
  TTimes = array of real;

  // the last round, to take it back
  TUndo = record
    Can: boolean;
    Round: TRound;
    Res: TRoundResult;
    Before: TRoundKind;
    Last: TCrew;
    Places, Again: TGuests;
    Closed: boolean;
    Picked: TGuest;      // chose the song of the round
    PickedAt: integer;   // when they had chosen before
  end;

  // a round that counted, for the titles at the end
  TBooked = record
    Round: TRound;
    Res: TRoundResult;
  end;
  TBookedList = array of TBooked;

  TPartyRules = class
    private
      fMet: array of record
        A, B: TGuest;
        Times: integer;
      end;
      fLast: TCrew;
      fBag: array of TRoundKind; // kinds that are still to come
      fBefore: TRoundKind;
      fLastSong: integer; // Index of the song sung last, -1 = none
      fOpener: TRoundKind;       // how the last party began
      fCloser: TRoundKind;       // how the last party ended before the final
      fTwist: TTwist;            // the last one
      fPlaces: TGuests;          // who was in the final, the best one first
      fAgain: TGuests;           // the final was a draw between these
      fEvent: TEventKind;        // the last one
      fCalm: integer;            // rounds since then
      fUndo: TUndo;
      fPick: TGuest;     // who chooses in the round that is shown
      fPickRound: TRound;
      fPickPlayed: integer;
      fQuizDone: boolean;        // guess the song was played at this party
      fQuizAt: integer;          // not before this round, -1 = not chosen yet
      function Met(A, B: TGuest): integer;
      procedure Meet(A, B: TGuest; Times: integer);
      function Left(G: TGuest): integer;
      function TurnsLeft: integer;
      function NextKind(Four: boolean): TRoundKind;
      function Closer: TRoundKind; // the round for everybody at the end, not the one of the last party
      function Finalists: TGuests;
      function Pick: TRound;
      function QuizNow: boolean;
      procedure QuizSides(var R: TRound);
      function AllAtOnce: boolean;
      function Chief: TGuest;
      procedure Everybody(var R: TRound; const List: TGuests);
      procedure ChoosePair(NotA, NotB: TGuest; out A, B: TGuest);
      function Better(A, B: TGuest): boolean;
      procedure Count(const R: TRound; const Res: TRoundResult; Sign: integer);
    public
      Guests: TGuests;
      Songs: array of TPartySong;
      Mics: integer;
      Forced: integer;   // for tests: a TRoundKind, -1 = as usual
      ForcedEvent: integer;
      ForcedTwist: integer;          // for test runs: this twist whenever it can be
      Goal: integer;     // turns for everybody
      Played: integer;   // rounds
      Closed: boolean;   // the last round, the one for everybody, is over
      Champion: TGuest;  // won the final
      QuizReady: boolean; // there are enough known songs for guess the song, see PickQuiz
      TryQuiz: boolean;   // once, to try it: guess the song as the second round (see TParty.Start)
      History: TBookedList; // every round that counted, in order
      constructor Create;
      destructor Destroy; override;
      procedure Clear;
      function Add(const Name: UTF8String; Tag: pointer): TGuest;
      function Find(Tag: pointer): TGuest;
      procedure Come(G: TGuest); // late, or back again
      procedure Leave(G: TGuest);
      function Present: integer;
      function RoundsLeft: integer; // with the final, 0 = the party is over
      function Draw: TRound;
      function DrawEvent(var R: TRound): TPartyEvent; // a star changes its owner at once
      function Judge(const R: TRound; Points1, Points2: integer): TRoundResult; overload;
      function Judge(const R: TRound; const Points: array of integer): TRoundResult; overload;
      procedure Book(const R: TRound; const Res: TRoundResult);
      procedure Undo; // the last round does not count
      procedure Sung(N: integer); // the song at place N in Songs was sung
      procedure SkipQuiz; // drawn again: not guess the song now, maybe later
      function Offer(const Before: TOffer; Known: boolean; Bare: boolean = false): TOffer; // up to three
      function BareLeft: integer; // songs not sung yet that have a track without the voice
      // what happens in the middle of the song; Bare: it has a track without the voice
      function TwistFor(const R: TRound; Bare: boolean): TTwist;
      function Chooser(const R: TRound): TGuest; // picks the song: everybody in turn
      function Ranking: TGuests;
      function PlaceOf(const List: TGuests; I: integer): integer; // of a ranking, from 1; equal stars, equal place
      function Winners: TGuests;
      function IsReplay: boolean;     // the final was a draw
  end;

const
  MIN_SONGS = 3;
  KNOWN_TIMES = 2;   // a song sung as often is known
  DRAW_POINTS = 100; // less of a difference is a draw
  MAX_CREW = 8;      // in one round
  USUAL_POINTS = 6600;    // somebody nobody knows: what people usually get in their first songs
  // together: a little more than both usually get, so about every second pair makes it.
  // Checked against real scores in December 2026: 1.15 left one pair in six, double points made it two in three.
  TEAM_FACTOR = 1.05;
  TEAM_MIN = 12500;
  TEAM_MAX = 18500;
  RELAY_PART = 11;        // seconds that everybody has the microphone in a relay, at least

// Turns for everybody in a short (0), normal (1) and long (2) party, so that
// nobody sings more often than the others.
function GoalFor(People, HowLong: integer): integer;
function RoundsFor(People, Goal: integer): integer; // without the final
// singers against each other; only there double points make sense
function Competitive(Kind: TRoundKind): boolean;

// The part of a song that is sung: one to two minutes with the chorus in it,
// from the beginning if possible. Chorus <= 0: nobody knows where it is.
function ChoosePart(const Lines: TLineTimes; Chorus: real; out First, Last: integer): boolean;
// When the microphones are handed over: at the longest pauses, each pair sings about equally long.
function SwapTimes(const Lines: TLineTimes; First, Last: integer): TTimes;
// The same for a relay: everybody once, or twice in a long part. nil = too short
function RelayTimes(const Lines: TLineTimes; First, Last, People: integer): TTimes;

function IsRelay(const R: TRound): boolean;
// A party begins with something that is more than a duel and that everybody understands at once.
function CanOpen(Kind: TRoundKind; People, Mics: integer): boolean;
function SideOf(const R: TRound; Who: integer): integer;
function SidesOf(const R: TRound): integer;
// how loud the voice of the record is in the next frame, 0..1: Own is what the party set last
// (below 0 = nothing yet, then Start), it moves to Target by at most Step
function NextShare(Own, Target, Start, Step: single): single;
// the share that is heard is not the one the party wants: the song was opened again, set it anew
function ShareLost(Wanted, Heard: single): boolean;

implementation

uses
  Math;

const
  FEW = 5; // with more people a round for everybody is not a turn, the party would be over too soon

function IsRelay(const R: TRound): boolean;
begin
  Result := (R.Kind = rkPotato) or ((R.Kind = rkFinal) and (R.Size > 2));
end;

function CanOpen(Kind: TRoundKind; People, Mics: integer): boolean;
begin
  case Kind of
    rkTogether:       Result := true;
    rkGaps:           Result := (People = 2) or (People > MAX_CREW); // few others are left
    rkRace:           Result := Mics >= 2;
    rkSwap:           Result := (Mics >= 2) and (People >= 4);
    rkMystery:        Result := true; // a duel, but nobody knows the song
    // a duel is dull, without notes nobody learns what they are, everybody at once is how it ends
    else              Result := false;
  end;
end;

function SideOf(const R: TRound; Who: integer): integer;
begin
  Result := Who;
  if R.Kind in [rkSwap, rkQuiz] then
    Result := Who mod 2
  else if R.Kind = rkBoss then
    Result := Ord(Who > 0);
end;

function NextShare(Own, Target, Start, Step: single): single;
begin
  if Own < 0 then
    Result := Start
  else if Abs(Target - Own) > 0.004 then
    Result := Own + EnsureRange(Target - Own, -Step, Step)
  else
    Result := Own;
  Result := EnsureRange(Result, 0, 1);
end;

function ShareLost(Wanted, Heard: single): boolean;
begin
  Result := Abs(Wanted - Heard) > 0.001;
end;

function SidesOf(const R: TRound): integer;
begin
  Result := 2;
  if IsRelay(R) then
    Result := R.Size;
end;

function GoalFor(People, HowLong: integer): integer;
begin
  if People <= 3 then
    Result := 3 + 2 * HowLong
  else if Odd(People) then
    Result := 2 + 2 * HowLong
  else if People >= 8 then
    Result := 1 + HowLong
  else
    Result := 2 + HowLong;
end;

function Competitive(Kind: TRoundKind): boolean;
begin
  Result := Kind in [rkDuel, rkBlind, rkGaps, rkSwap, rkRace, rkBoss, rkPotato, rkMystery, rkBare, rkClosest, rkHold, rkFinal];
end;

function RoundsFor(People, Goal: integer): integer;
begin
  Result := (People * Goal + 1) div 2;
  // some rounds are for everybody
  if (People > 2) and (People <= FEW) then
    Result := Round(People * Goal / 2.5) + 1
  else if (People > FEW) and (People <= MAX_CREW) then
    Result := Round(Result * 1.2) + 1;
end;

function ChoosePart(const Lines: TLineTimes; Chorus: real; out First, Last: integer): boolean;
const
  AFTER_CHORUS = 25;
  LEAST = 60;
  MOST = 120;
  LEAD = 75; // before the chorus
var
  I: integer;
  Gap: real;
begin
  First := 0;
  Last := High(Lines);
  if Length(Lines) < 4 then
    Exit(false);
  if (Chorus <= Lines[0].Start) or (Chorus >= Lines[High(Lines)].Stop) then
    Chorus := Lines[0].Start + 45;

  // a long way to the chorus: start at a pause before it
  if Chorus - Lines[0].Start > LEAD + 10 then
  begin
    Gap := -1;
    for I := 1 to High(Lines) do
      if (Lines[I].Start >= Chorus - LEAD) and (Lines[I].Start <= Chorus - LEAD / 2) and (Lines[I].Start - Lines[I - 1].Stop > Gap) then
      begin
        Gap := Lines[I].Start - Lines[I - 1].Stop;
        First := I;
      end;
    // nobody sings in the minute before the chorus
    if First = 0 then
      while (First < High(Lines)) and (Lines[First].Start < Chorus - LEAD) do
        Inc(First);
  end;

  Last := First;
  while (Last < High(Lines)) and ((Lines[Last].Stop < Chorus + AFTER_CHORUS) or (Lines[Last].Stop - Lines[First].Start < LEAST)) do
    Inc(Last);
  while (Last > First) and (Lines[Last].Stop - Lines[First].Start > MOST) do
    Dec(Last);
  // the chorus is close to the end of the song
  while (First > 0) and (Lines[Last].Stop - Lines[First].Start < LEAST) and (Lines[Last].Stop - Lines[First - 1].Start <= MOST) do
    Dec(First);
  Result := (Last - First >= 3) and (Lines[Last].Stop - Lines[First].Start >= 20);
end;

function SwapTimes(const Lines: TLineTimes; First, Last: integer): TTimes;
var
  I, K, N, At, Before: integer;
  Long, Ideal, Value, Best: real;
begin
  Result := nil;
  Long := Lines[Last].Stop - Lines[First].Start;
  // an odd number, so that both sing the same number of parts
  if Long >= 72 then
    N := 3
  else
    N := 1;
  Before := First;
  for K := 1 to N do
  begin
    Ideal := Lines[First].Start + Long * K / (N + 1);
    At := -1;
    Best := 0;
    for I := Before + 1 to Last do
      if Abs(Lines[I - 1].Stop - Ideal) < Long / (N + 1) * 0.4 then
      begin
        Value := Min(4, Lines[I].Start - Lines[I - 1].Stop) - Abs(Lines[I - 1].Stop - Ideal) * 0.1;
        if (At < 0) or (Value > Best) then
        begin
          At := I;
          Best := Value;
        end;
      end;
    if At < 0 then
      Continue;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Lines[At - 1].Stop;
    Before := At;
  end;
  // the first pair would sing more often
  if Length(Result) = 2 then
    SetLength(Result, 1);
end;

function RelayTimes(const Lines: TLineTimes; First, Last, People: integer): TTimes;
var
  I, K, N, At, Before: integer;
  Long, Ideal, Value, Best: real;
begin
  Result := nil;
  Long := Lines[Last].Stop - Lines[First].Start;
  N := People * EnsureRange(Trunc(Long / (People * RELAY_PART)), 1, 2);
  if Last - First + 1 < N then
    N := People;
  if (Last - First + 1 < N) or (Long / N < RELAY_PART / 2) then
    Exit;
  Before := First;
  for K := 1 to N - 1 do
  begin
    Ideal := Lines[First].Start + Long * K / N;
    At := Before + 1;
    Best := -MaxInt;
    // a line for everybody who comes after this
    for I := Before + 1 to Last - (N - 1 - K) do
    begin
      Value := Min(3, Lines[I].Start - Lines[I - 1].Stop) - Abs(Lines[I - 1].Stop - Ideal) * 0.5;
      if Value > Best then
      begin
        At := I;
        Best := Value;
      end;
    end;
    SetLength(Result, K);
    Result[K - 1] := Lines[At - 1].Stop;
    Before := At;
  end;
end;

constructor TGuest.Create(const AName: UTF8String; ATag: pointer);
begin
  inherited Create;
  Name := AName;
  Tag := ATag;
  Here := true;
  Gone := -1;
  Usual := -1;
  ChoseAt := -1;
end;

function TGuest.Expected: integer;
begin
  if (Count > 0) and (Usual >= 0) then
    Result := (Average + Usual) div 2
  else if Count > 0 then
    Result := Average
  else if Usual >= 0 then
    Result := Usual
  else
    Result := USUAL_POINTS;
end;

function TGuest.Average: integer;
begin
  if Count = 0 then
    Result := -1
  else
    Result := Points div Count;
end;

// ---------------------------------------------------------------- guests

constructor TPartyRules.Create;
begin
  inherited;
  Forced := -1;
  ForcedEvent := -1;
  ForcedTwist := -1;
  fLastSong := -1;
end;

destructor TPartyRules.Destroy;
begin
  Clear;
  inherited;
end;

procedure TPartyRules.Clear;
var
  I: integer;
begin
  for I := 0 to High(Guests) do
    Guests[I].Free;
  Guests := nil;
  Songs := nil;
  fLastSong := -1;
  fMet := nil;
  fBag := nil;
  fBefore := fOpener; // the next party begins with another kind
  fTwist := twNone;
  FillChar(fLast, SizeOf(fLast), 0);
  Champion := nil;
  Closed := false;
  fPlaces := nil;
  fAgain := nil;
  fEvent := evNone;
  fCalm := 0;
  fUndo := Default(TUndo);
  fPick := nil;
  fQuizDone := false;
  fQuizAt := -1;
  TryQuiz := false;
  Played := 0;
  History := nil;
end;

function TPartyRules.Add(const Name: UTF8String; Tag: pointer): TGuest;
begin
  Result := TGuest.Create(Name, Tag);
  SetLength(Guests, Length(Guests) + 1);
  Guests[High(Guests)] := Result;
end;

function TPartyRules.Find(Tag: pointer): TGuest;
var
  I: integer;
begin
  Result := nil;
  for I := 0 to High(Guests) do
    if Guests[I].Tag = Tag then
      Exit(Guests[I]);
end;

// starts level with the others: their fewest turns and their usual stars
procedure TPartyRules.Come(G: TGuest);
var
  I, N, Least, Stars, Picks: integer;
begin
  fPick := nil; // the one who comes back may sing in this round
  // back before a round was sung: as if nothing had happened
  if G.Gone = Played then
  begin
    G.Here := true;
    Exit;
  end;
  N := 0;
  Least := MaxInt;
  Picks := MaxInt;
  Stars := 0;
  for I := 0 to High(Guests) do
    if Guests[I].Here and (Guests[I] <> G) then
    begin
      Inc(N);
      Least := Min(Least, Guests[I].Turns);
      Picks := Min(Picks, Guests[I].Chose);
      Inc(Stars, Guests[I].Stars);
    end;
  G.Here := true;
  // a late one does not choose many songs in a row to catch up
  if N > 0 then
    G.Chose := Max(G.Chose, Picks);
  if (N = 0) or (G.Turns >= Least) then
    Exit;
  G.Stars := Max(G.Stars, Round(Stars / N));
  G.Turns := Least;
end;

procedure TPartyRules.Leave(G: TGuest);
begin
  G.Here := false;
  G.Gone := Played;
  fPick := nil; // perhaps the one who was to choose
end;

function TPartyRules.Present: integer;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to High(Guests) do
    Inc(Result, Ord(Guests[I].Here));
end;

function TPartyRules.Left(G: TGuest): integer;
begin
  Result := 0;
  if G.Here then
    Result := Max(0, Goal - G.Turns);
end;

function TPartyRules.TurnsLeft: integer;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to High(Guests) do
    Inc(Result, Left(Guests[I]));
end;

function TPartyRules.RoundsLeft: integer;
begin
  if Assigned(Champion) or (Present < 2) then
    Exit(0);
  Result := (TurnsLeft + 1) div 2;
  if AllAtOnce and not Closed then
    Inc(Result);
  // a final only if it is not clear who won
  if (Result = 0) and (Length(Finalists) > 1) then
    Result := 1;
end;

// The last round counts twice, so everybody sings in it if one song is enough for that.
function TPartyRules.AllAtOnce: boolean;
begin
  Result := (Present > 2) and (Present <= MAX_CREW);
end;

// ---------------------------------------------------------------- draw

function TPartyRules.Met(A, B: TGuest): integer;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to High(fMet) do
    if ((fMet[I].A = A) and (fMet[I].B = B)) or ((fMet[I].A = B) and (fMet[I].B = A)) then
      Exit(fMet[I].Times);
end;

procedure TPartyRules.Meet(A, B: TGuest; Times: integer);
var
  I: integer;
begin
  for I := 0 to High(fMet) do
    if ((fMet[I].A = A) and (fMet[I].B = B)) or ((fMet[I].A = B) and (fMet[I].B = A)) then
    begin
      Inc(fMet[I].Times, Times);
      Exit;
    end;
  SetLength(fMet, Length(fMet) + 1);
  fMet[High(fMet)].A := A;
  fMet[High(fMet)].B := B;
  fMet[High(fMet)].Times := Times;
end;

// Whoever sang least. After that: two who did not meet yet, and did not sing just now.
procedure TPartyRules.ChoosePair(NotA, NotB: TGuest; out A, B: TGuest);
var
  I, K, N: integer;
  Cost, Best: int64;
begin
  A := nil;
  B := nil;
  Best := High(int64);
  for I := 0 to High(Guests) do
    for K := I + 1 to High(Guests) do
    begin
      if not (Guests[I].Here and Guests[K].Here) or (Guests[I] = NotA) or (Guests[I] = NotB) or (Guests[K] = NotA) or (Guests[K] = NotB) then
        Continue;
      Cost := int64(Guests[I].Turns + Guests[K].Turns) * 1000000 + Met(Guests[I], Guests[K]) * 10000;
      for N := 0 to High(fLast) do
        if (fLast[N] = Guests[I]) or (fLast[N] = Guests[K]) then
          Inc(Cost, 1000);
      Inc(Cost, Random(900));
      if Cost < Best then
      begin
        Best := Cost;
        A := Guests[I];
        B := Guests[K];
      end;
    end;
  // the same person is not always at the first microphone
  if Random(2) = 0 then
  begin
    NotA := A;
    A := B;
    B := NotA;
  end;
end;

function TPartyRules.Closer: TRoundKind;
begin
  Result := rkPotato;
  if fCloser = rkPotato then
    Result := rkBoss;
  // not how this party began, and never twice in a row
  if (Played > 0) and (fOpener = Result) then
    Result := TRoundKind(IfThen(Result = rkPotato, Ord(rkBoss), Ord(rkPotato)));
  if fBefore = Result then
    Result := TRoundKind(IfThen(Result = rkPotato, Ord(rkBoss), Ord(rkPotato)));
end;

function TPartyRules.NextKind(Four: boolean): TRoundKind;
var
  I, K, N, Try_, Sum: integer;
  T: TRoundKind;
  All, LastTurn: boolean;

  // with these people and microphones, now
  function Possible(Kind: TRoundKind): boolean;
  begin
    case Kind of
      rkSwap:           Result := (Mics >= 2) and Four;
      rkRace, rkClosest, rkHold: Result := Mics >= 2;
      // with a round for everybody at the end, it is that one
      rkBoss, rkPotato: Result := All and not (AllAtOnce and not Closed);
      rkBare:           Result := BareLeft >= MIN_SONGS;
      else              Result := true;
    end;
  end;

  // at this party, maybe not in this round
  function Sometimes(Kind: TRoundKind): boolean;
  begin
    case Kind of
      rkSwap:           Result := (Mics >= 2) and (Present >= 4);
      rkBoss, rkPotato: Result := (Present >= 3) and (Present <= MAX_CREW);
      rkBare:           Result := BareLeft >= MIN_SONGS;
      else              Result := Possible(Kind);
    end;
  end;

  function InBag(Kind: TRoundKind): boolean;
  var
    M: integer;
  begin
    Result := false;
    for M := 0 to High(fBag) do
      Result := Result or (fBag[M] = Kind);
  end;

begin
  Result := rkDuel;
  All := (Present >= 3) and (Present <= MAX_CREW);
  LastTurn := All;
  Sum := 0;
  for I := 0 to High(Guests) do
    if Guests[I].Here then
    begin
      Inc(Sum, Left(Guests[I]));
      LastTurn := LastTurn and (Left(Guests[I]) = 1);
      if Present <= FEW then
        All := All and (Left(Guests[I]) > 0);
    end;
  // everybody has one turn and they are an odd number: together, so that nobody has to fill up
  // not right after one for everybody: then somebody fills up
  if LastTurn and (Present <= FEW) and Odd(Sum) and not (fBefore in [rkBoss, rkPotato]) then
    Exit(Closer);

  // every kind once before one comes again
  for Try_ := 1 to 2 do
  begin
    for I := 0 to High(fBag) do
      if (fBag[I] <> fBefore) and Possible(fBag[I]) and ((Played > 0) or CanOpen(fBag[I], Present, Mics)) then
      begin
        // it stays until it was sung, after "draw again" the others come first
        Result := fBag[I];
        for K := I to High(fBag) - 1 do
          fBag[K] := fBag[K + 1];
        fBag[High(fBag)] := Result;
        Exit;
      end;
    N := Length(fBag);
    for T := rkDuel to rkHold do
      if not InBag(T) and Sometimes(T) then
      begin
        SetLength(fBag, Length(fBag) + 1);
        fBag[High(fBag)] := T;
      end;
    for I := High(fBag) downto N + 1 do
    begin
      K := N + Random(I - N + 1);
      T := fBag[I];
      fBag[I] := fBag[K];
      fBag[K] := T;
    end;
  end;
end;

// Everybody who has at least as many stars as the second one. Nobody is left out because of
// something that is not on the screen.
function TPartyRules.Finalists: TGuests;
var
  I: integer;
  List: TGuests;
begin
  Result := nil;
  for I := 0 to High(fAgain) do
    if fAgain[I].Here then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := fAgain[I];
    end;
  if Length(Result) > 1 then
    Exit;
  Result := nil;
  List := Ranking;
  for I := 0 to High(List) do
    if List[I].Here and (List[I].Stars = List[0].Stars) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := List[I];
    end;
  // too many for one song: they win together
  if Length(Result) > MAX_CREW then
    Result := nil;
end;

// in any order behind those who are in it already
procedure TPartyRules.Everybody(var R: TRound; const List: TGuests);
var
  I, K, N: integer;
begin
  N := R.Size;
  for I := 0 to High(List) do
    if (R.Size < MAX_CREW) and ((N = 0) or (List[I] <> R.Who[0])) then
    begin
      K := N + Random(R.Size - N + 1);
      R.Who[R.Size] := R.Who[K];
      R.Who[K] := List[I];
      Inc(R.Size);
    end;
end;

function TPartyRules.Draw: TRound;
var
  Turns: integer;
begin
  Result := Pick;
  Turns := 0;
  if not Result.Extra then
    Turns := Result.Size - Ord(Result.Helper >= 0);
  if AllAtOnce then
    Result.Last := (Result.Kind <> rkFinal) and ((TurnsLeft = 0) or
      ((Result.Kind in [rkBoss, rkPotato]) and (Result.Size = Present) and (TurnsLeft = Turns)))
  else
    Result.Last := (Present = 2) and (Result.Kind <> rkFinal) and (TurnsLeft = Turns);
end;

function TPartyRules.Pick: TRound;
var
  I, Most, Waiting, Sum: integer;
  List: TGuests;
begin
  Result := Default(TRound);
  Result.Helper := -1;
  if RoundsLeft = 0 then
    Exit;

  if (TurnsLeft = 0) and AllAtOnce and not Closed then
    Result.Kind := Closer
  else if TurnsLeft = 0 then
  begin
    Result.Kind := rkFinal;
    Everybody(Result, Finalists);
    Result.Turbo := (Result.Size = 2) and Competitive(rkFinal);
    Exit;
  end;

  if ((TurnsLeft > 0) and (Forced = Ord(rkQuiz))) or ((Forced < 0) and QuizNow) then
  begin
    QuizSides(Result);
    Exit;
  end;

  Most := 0;
  for I := 0 to High(Guests) do
    Most := Max(Most, Left(Guests[I]));
  // only people with equally few turns, otherwise two of them are up again right after a swap
  Waiting := 0;
  for I := 0 to High(Guests) do
    Inc(Waiting, Ord(Left(Guests[I]) = Most));
  if TurnsLeft > 0 then
    Result.Kind := NextKind(Waiting >= 4);
  if (TurnsLeft > 0) and (Forced >= 0) and (Forced <> Ord(rkQuiz)) and ((Forced <> Ord(rkSwap)) or (Waiting >= 4)) then
    Result.Kind := TRoundKind(Forced);
  Result.Turbo := (Played > 0) and (TurnsLeft > 0) and Competitive(Result.Kind) and not (Result.Kind in [rkRace, rkPotato, rkClosest, rkHold]) and (fTwist <> twTurbo) and (ForcedTwist < 0) and (Random(100) < 35);

  if Result.Kind in [rkBoss, rkPotato] then
  begin
    Result.Extra := (Present > FEW) or (TurnsLeft = 0);
    List := nil;
    for I := 0 to High(Guests) do
      if Guests[I].Here then
      begin
        SetLength(List, Length(List) + 1);
        List[High(List)] := Guests[I];
      end;
    if Result.Kind = rkBoss then
    begin
      Result.Who[0] := Chief;
      Result.Size := 1;
    end;
    Everybody(Result, List);
    Exit;
  end;

  Result.Size := 2;
  ChoosePair(nil, nil, Result.Who[0], Result.Who[1]);
  if Result.Kind = rkSwap then
  begin
    Result.Size := 4;
    ChoosePair(Result.Who[0], Result.Who[1], Result.Who[2], Result.Who[3]);
  end;
  for I := 0 to Result.Size - 1 do
    if Left(Result.Who[I]) = 0 then
      Result.Helper := I;

  if Result.Kind = rkTogether then
  begin
    Sum := Result.Who[0].Expected + Result.Who[1].Expected;
    // more than both usually get: they have to be at their best
    Result.Target := EnsureRange(Round(Sum * TEAM_FACTOR / 500) * 500, TEAM_MIN, TEAM_MAX);
  end
  else if Result.Kind = rkRace then
  begin
    Sum := Min(Result.Who[0].Expected, Result.Who[1].Expected);
    // somewhere in the chorus
    Result.Target := EnsureRange(Round(Sum * 0.7 / 500) * 500, 1500, 6000);
  end
  else if Result.Kind = rkClosest then
  begin
    Sum := Min(Result.Who[0].Expected, Result.Who[1].Expected);
    // well before the end, so that both have to stop in time; not a round number, that is too easy to guess
    Result.Target := EnsureRange(Round(Sum * (0.4 + Random(20) / 100) / 10) * 10, 1500, 5000);
    if Result.Target mod 500 = 0 then
      Inc(Result.Target, IfThen(Result.Target >= 5000, -130, 130));
  end;
end;

// Guess the song: once per party, as a break. Not as the first round, not as one of the last
// two, and only if it fits into one screen and there are songs for it.
function TPartyRules.QuizNow: boolean;
begin
  Result := false;
  if fQuizDone or not QuizReady or (Present < 2) or (Present > MAX_CREW) then
    Exit;
  if TryQuiz and (Played >= 1) and (RoundsLeft >= 2) then
    Exit(true);
  if (Played < 2) or (RoundsLeft < 3) then
    Exit;
  // somewhere in the first two thirds of the party
  if fQuizAt < 0 then
    fQuizAt := 2 + Random(Max(1, (Played + RoundsLeft) * 2 div 3 - 2));
  Result := Played >= fQuizAt;
end;

procedure TPartyRules.SkipQuiz;
begin
  fQuizAt := Played + 1;
end;

// Everybody, in two sides with about the same stars: the best one left, the next two right,
// the next two left... Who[even] is the left side, Who[odd] the right one, see SideOf.
procedure TPartyRules.QuizSides(var R: TRound);
var
  List: TGuests;
  Sides: array[0..1] of TGuests;
  I, K, S: integer;
  G: TGuest;
begin
  R.Kind := rkQuiz;
  R.Extra := true;
  R.Helper := -1;
  R.Turbo := false;
  List := nil;
  for I := 0 to High(Guests) do
    if Guests[I].Here then
    begin
      SetLength(List, Length(List) + 1);
      List[High(List)] := Guests[I];
    end;
  // most stars first, in any order among equal ones
  for I := High(List) downto 1 do
  begin
    K := Random(I + 1);
    G := List[I];
    List[I] := List[K];
    List[K] := G;
  end;
  for I := 1 to High(List) do
  begin
    G := List[I];
    K := I;
    while (K > 0) and (List[K - 1].Stars < G.Stars) do
    begin
      List[K] := List[K - 1];
      Dec(K);
    end;
    List[K] := G;
  end;
  Sides[0] := nil;
  Sides[1] := nil;
  for I := 0 to High(List) do
  begin
    S := Ord((I mod 4) in [1, 2]);
    SetLength(Sides[S], Length(Sides[S]) + 1);
    Sides[S][High(Sides[S])] := List[I];
  end;
  // who is left or right is chance; with an odd number the left side has one more, Who alternates
  if (Length(Sides[0]) < Length(Sides[1])) or ((Length(Sides[0]) = Length(Sides[1])) and (Random(2) = 0)) then
  begin
    List := Sides[0];
    Sides[0] := Sides[1];
    Sides[1] := List;
  end;
  R.Size := 0;
  for I := 0 to Max(Length(Sides[0]), Length(Sides[1])) - 1 do
    for S := 0 to 1 do
      if I < Length(Sides[S]) then
      begin
        R.Who[R.Size] := Sides[S][I];
        Inc(R.Size);
      end;
end;

// the one with the most stars, one of them if there are several
function TPartyRules.Chief: TGuest;
var
  I, N: integer;
begin
  Result := nil;
  N := 0;
  for I := 0 to High(Guests) do
    if Guests[I].Here then
    begin
      if (Result = nil) or (Guests[I].Stars > Result.Stars) then
        N := 0
      else if Guests[I].Stars < Result.Stars then
        Continue;
      Inc(N);
      if Random(N) = 0 then
        Result := Guests[I];
    end;
end;

// Something happens before every second round, never the same twice in a row. In the last
// round every star counts twice, and nobody loses one to chance any more.
function TPartyRules.DrawEvent(var R: TRound): TPartyEvent;
var
  I, N: integer;
  First, Last: TGuest;
  Clear_: boolean;
  Can: array of TEventKind;

  procedure Maybe(Kind: TEventKind);
  begin
    if Kind = fEvent then
      Exit;
    SetLength(Can, Length(Can) + 1);
    Can[High(Can)] := Kind;
  end;

begin
  Result := Default(TPartyEvent);
  if (R.Kind = rkFinal) or (R.Size = 0) or (ForcedEvent = 0) then
    Exit;
  // the lot decides how the party begins
  if Played = 0 then
  begin
    Result.Kind := evOpening;
    Exit;
  end;

  if ForcedEvent >= 0 then
    Result.Kind := TEventKind(ForcedEvent)
  else if R.Last then
    Result.Kind := evDouble
  else
  begin
    Inc(fCalm);
    if Random(100) >= IfThen(fCalm > 1, 80, 35) then
      Exit;
  end;

  // one first and one last, clearly
  First := nil;
  Last := nil;
  for I := 0 to High(Guests) do
    if Guests[I].Here then
    begin
      if (First = nil) or (Guests[I].Stars > First.Stars) then
        First := Guests[I];
      if (Last = nil) or (Guests[I].Stars < Last.Stars) then
        Last := Guests[I];
    end;
  Clear_ := First.Stars - Last.Stars >= 2;
  for I := 0 to High(Guests) do
    if Guests[I].Here and (Guests[I] <> First) and (Guests[I] <> Last) then
      Clear_ := Clear_ and (Guests[I].Stars <> First.Stars) and (Guests[I].Stars <> Last.Stars);

  if Result.Kind = evNone then
  begin
    Can := nil;
    Maybe(evDouble);
    Maybe(evGift);
    if Clear_ then
      Maybe(evSteal);
    Result.Kind := Can[Random(Length(Can))];
  end;
  if (Result.Kind = evSteal) and (First.Stars <= Last.Stars) then
    Result.Kind := evGift;

  fEvent := Result.Kind;
  fCalm := 0;
  case Result.Kind of
    evDouble:
      R.Twice := true;
    evSteal:
      begin
        Result.Robbed := First;
        Result.Lucky := Last;
        Dec(First.Stars);
        Inc(Last.Stars);
      end;
    evGift:
      begin
        N := Random(Present);
        for I := 0 to High(Guests) do
          if Guests[I].Here then
          begin
            if N = 0 then
              Result.Lucky := Guests[I];
            Dec(N);
          end;
        Inc(Result.Lucky.Stars);
      end;
  end;
end;

// ---------------------------------------------------------------- stars

function TPartyRules.Judge(const R: TRound; Points1, Points2: integer): TRoundResult;
begin
  Result := Judge(R, [Points1, Points2]);
end;

function TPartyRules.Judge(const R: TRound; const Points: array of integer): TRoundResult;
const
  HELD = 1000000; // more than any points
var
  I, N, Best, Second: integer;
  Near: array[0..7] of integer;
begin
  Result := Default(TRoundResult);
  Result.Winner := -1;
  N := Min(SidesOf(R), Length(Points));
  for I := 0 to N - 1 do
    Result.Points[I] := Points[I];

  if R.Kind = rkTogether then
    Result.Made := Points[0] + Points[1] >= R.Target;

  // nearer is better: the distance counts, not the points;
  // hold the line: who is still in comes first, the points only between equals
  for I := 0 to N - 1 do
  begin
    if R.Kind = rkClosest then
      Near[I] := -Abs(Points[I] - R.Target)
    else
      Near[I] := Points[I];
    if (R.Kind = rkHold) and (I <= 1) and R.Held[I] then
      Inc(Near[I], HELD);
  end;
  Best := -MaxInt;
  Second := -MaxInt;
  for I := 0 to N - 1 do
    if Near[I] > Best then
    begin
      Second := Best;
      Best := Near[I];
      Result.Winner := I;
    end
    else
      Second := Max(Second, Near[I]);
  if (R.Kind = rkTogether) or (Best = Second) then
    Result.Winner := -1;
  // a little more is luck, unless it is for the title or everybody has seen who was first
  if not (R.Kind in [rkFinal, rkRace]) and not IsRelay(R) and (Best - Second < DRAW_POINTS) then
    Result.Winner := -1;
  if R.Kind = rkFinal then
    Exit;

  for I := 0 to N - 1 do
  begin
    Result.Stars[I] := 1;
    if R.Kind = rkTogether then
      Inc(Result.Stars[I], Ord(Result.Made))
    else if Result.Winner >= 0 then
      Inc(Result.Stars[I], Ord(Result.Winner = I))
    else if (Points[I] > 0) and (Best - Near[I] < IfThen(IsRelay(R), 1, DRAW_POINTS)) then
      Inc(Result.Stars[I]);
    // nobody guessed a single song: no star for just being there
    if (R.Kind = rkQuiz) and (Best <= 0) then
      Result.Stars[I] := 0;
    if R.Twice then
      Result.Stars[I] := 2 * Result.Stars[I];
  end;
end;

procedure TPartyRules.Book(const R: TRound; const Res: TRoundResult);
var
  I, K, N, Best: integer;
  Placed: array[0..MAX_CREW-1] of integer;
  Old: TGuests;

  function InFinal(G: TGuest): boolean;
  var
    M: integer;
  begin
    Result := false;
    for M := 0 to R.Size - 1 do
      Result := Result or (R.Who[M] = G);
  end;

begin
  // this kind had its turn
  N := 0;
  for I := 0 to High(fBag) do
    if fBag[I] <> R.Kind then
    begin
      fBag[N] := fBag[I];
      Inc(N);
    end;
  SetLength(fBag, N);

  fUndo.Can := true;
  fUndo.Round := R;
  fUndo.Res := Res;
  fUndo.Before := fBefore;
  fUndo.Closed := Closed;
  fUndo.Last := fLast;
  fUndo.Places := Copy(fPlaces);
  fUndo.Again := Copy(fAgain);
  // who chose the song of this round
  fUndo.Picked := nil;
  if R.Kind <> rkQuiz then
    fUndo.Picked := Chooser(R);
  if Assigned(fUndo.Picked) then
  begin
    fUndo.PickedAt := fUndo.Picked.ChoseAt;
    Inc(fUndo.Picked.Chose);
    fUndo.Picked.ChoseAt := Played;
  end;
  fPick := nil;

  if Played = 0 then
    fOpener := R.Kind;
  if R.Last and (R.Kind in [rkBoss, rkPotato]) then
    fCloser := R.Kind;
  if R.Twist <> twNone then
    fTwist := R.Twist;
  Inc(Played);
  fQuizDone := fQuizDone or (R.Kind = rkQuiz);
  SetLength(History, Length(History) + 1);
  History[High(History)].Round := R;
  History[High(History)].Res := Res;
  fBefore := R.Kind;
  Closed := Closed or R.Last;
  for I := 0 to High(fLast) do
    fLast[I] := R.Who[I];
  Count(R, Res, 1);
  if R.Kind <> rkFinal then
    Exit;

  // the best one first; who was in an earlier final but not in this one stays behind them
  for I := 0 to R.Size - 1 do
  begin
    K := I;
    while (K > 0) and (Res.Points[I] > Res.Points[Placed[K - 1]]) do
    begin
      Placed[K] := Placed[K - 1];
      Dec(K);
    end;
    Placed[K] := I;
  end;
  Old := fPlaces;
  fPlaces := nil;
  SetLength(fPlaces, R.Size);
  for I := 0 to R.Size - 1 do
    fPlaces[I] := R.Who[Placed[I]];
  for I := 0 to High(Old) do
    if not InFinal(Old[I]) then
    begin
      SetLength(fPlaces, Length(fPlaces) + 1);
      fPlaces[High(fPlaces)] := Old[I];
    end;

  fAgain := nil;
  if Res.Winner >= 0 then
  begin
    Champion := R.Who[Res.Winner];
    Exit;
  end;
  // the best ones have the same number of points: they sing again
  Best := Res.Points[Placed[0]];
  for I := 0 to R.Size - 1 do
    if Res.Points[I] = Best then
    begin
      SetLength(fAgain, Length(fAgain) + 1);
      fAgain[High(fAgain)] := R.Who[I];
    end;
end;

procedure TPartyRules.Undo;
begin
  if not fUndo.Can then
    Exit;
  fUndo.Can := false;
  Dec(Played);
  if fUndo.Round.Kind = rkQuiz then
    fQuizDone := false;
  SetLength(History, Max(0, Length(History) - 1));
  fBefore := fUndo.Before;
  Closed := fUndo.Closed;
  fLast := fUndo.Last;
  Champion := nil;
  fPlaces := fUndo.Places;
  fAgain := fUndo.Again;
  if Assigned(fUndo.Picked) then
  begin
    Dec(fUndo.Picked.Chose);
    fUndo.Picked.ChoseAt := fUndo.PickedAt;
  end;
  fPick := nil;
  Count(fUndo.Round, fUndo.Res, -1);
end;

// Sign -1 takes it back
procedure TPartyRules.Count(const R: TRound; const Res: TRoundResult; Sign: integer);
var
  I: integer;
begin
  for I := 0 to R.Size - 1 do
  begin
    if (R.Kind <> rkFinal) and (I <> R.Helper) then
    begin
      if not R.Extra then
        Inc(R.Who[I].Turns, Sign);
      Inc(R.Who[I].Stars, Sign * Res.Stars[SideOf(R, I)]);
    end;
    // a whole song alone at a microphone
    if (R.Size = 2) and not (R.Kind in [rkRace, rkClosest, rkHold, rkQuiz]) then
    begin
      Inc(R.Who[I].Points, Sign * Res.Points[I]);
      Inc(R.Who[I].Count, Sign);
    end;
  end;
  if ((R.Size = 2) or (R.Kind = rkSwap)) and (R.Kind <> rkQuiz) then
    Meet(R.Who[0], R.Who[1], Sign);
  if R.Kind = rkSwap then
    Meet(R.Who[2], R.Who[3], Sign);
end;

function TPartyRules.Better(A, B: TGuest): boolean;
var
  I: integer;
begin
  if Assigned(Champion) then
    for I := 0 to High(fPlaces) do
      if (fPlaces[I] = A) or (fPlaces[I] = B) then
        Exit((fPlaces[I] = A) and (A <> B));
  if A.Stars <> B.Stars then
    Exit(A.Stars > B.Stars);
  // only the order on the screen, it decides nothing
  Result := A.Average > B.Average;
end;

// who sang nothing is not in it
function TPartyRules.Ranking: TGuests;
var
  I, K: integer;
  G: TGuest;
begin
  Result := nil;
  for I := 0 to High(Guests) do
  begin
    G := Guests[I];
    if not G.Here and (G.Turns = 0) then
      Continue;
    K := Length(Result);
    SetLength(Result, K + 1);
    while (K > 0) and Better(G, Result[K - 1]) do
    begin
      Result[K] := Result[K - 1];
      Dec(K);
    end;
    Result[K] := G;
  end;
end;

function TPartyRules.PlaceOf(const List: TGuests; I: integer): integer;
var
  First: integer;
begin
  First := 0; // of those that are not in the final
  if Assigned(Champion) then
    First := Length(fPlaces);
  while (I > First) and (List[I].Stars = List[I - 1].Stars) do
    Dec(I);
  Result := I + 1;
end;

// several if the party ends early and they have the same number of stars
function TPartyRules.Winners: TGuests;
var
  I: integer;
  List: TGuests;
begin
  Result := nil;
  List := Ranking;
  for I := 0 to High(List) do
    if (I = 0) or (not Assigned(Champion) and (List[I].Stars = List[0].Stars)) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := List[I];
    end;
end;

function TPartyRules.IsReplay: boolean;
begin
  Result := Length(fAgain) > 1;
end;

// Only somebody who sings the round chooses: of them whoever chose least often in the party,
// with the same number whoever chose longest ago, then chance. It stays the same while the round
// is shown, the screen asks every frame.
function TPartyRules.Chooser(const R: TRound): TGuest;
var
  I, N: integer;
  G: TGuest;
  Same: boolean;
begin
  Same := Assigned(fPick) and (fPickPlayed = Played) and (fPickRound.Size = R.Size) and (fPickRound.Kind = R.Kind);
  for I := 0 to R.Size - 1 do
    Same := Same and (fPickRound.Who[I] = R.Who[I]);
  if Same then
    Exit(fPick);
  Result := nil;
  N := 0;
  for I := 0 to R.Size - 1 do
  begin
    G := R.Who[I];
    if G = nil then
      Continue;
    if (Result = nil) or (G.Chose < Result.Chose) or ((G.Chose = Result.Chose) and (G.ChoseAt < Result.ChoseAt)) then
    begin
      Result := G;
      N := 1;
    end
    else if (G.Chose = Result.Chose) and (G.ChoseAt = Result.ChoseAt) and (G <> Result) then
    begin
      // one of the equal ones, each with the same chance
      Inc(N);
      if Random(N) = 0 then
        Result := G;
    end;
  end;
  fPick := Result;
  fPickRound := R;
  fPickPlayed := Played;
end;

// ---------------------------------------------------------------- songs

// Two that people like to sing and one of all. Not the same artist twice, and
// if possible from different decades. Songs come again when all were sung.
function TPartyRules.BareLeft: integer;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to High(Songs) do
    Inc(Result, Ord(Songs[I].Bare and not Songs[I].Used));
end;

// Not every song, a surprise has to stay one. Never the same twice in a row. Instrumental ones
// only where the words can be seen and nobody hands over.
function TPartyRules.TwistFor(const R: TRound; Bare: boolean): TTwist;
var
  Can: array of TTwist;

  procedure Maybe(T: TTwist);
  begin
    if T = fTwist then
      Exit;
    SetLength(Can, Length(Can) + 1);
    Can[High(Can)] := T;
  end;

begin
  Result := twNone;
  if R.Turbo then
    Exit(twTurbo);
  if (ForcedTwist >= Ord(twDropOut)) and (ForcedTwist <= Ord(High(TTwist))) and Bare then
    Exit(TTwist(ForcedTwist));
  if (Played = 0) or not Bare or (R.Kind in [rkFinal, rkBare, rkSwap, rkPotato, rkHold]) or IsRelay(R) or (Random(100) >= 55) then
    Exit;
  Can := nil;
  Maybe(twDropOut);
  Maybe(twBackup);
  if not (R.Kind in [rkBlind, rkGaps]) then
    Maybe(twBlackout);
  if Length(Can) > 0 then
    Result := Can[Random(Length(Can))];
end;

procedure TPartyRules.Sung(N: integer);
begin
  Songs[N].Used := true;
  fLastSong := Songs[N].Index;
end;

function TPartyRules.Offer(const Before: TOffer; Known: boolean; Bare: boolean): TOffer;
var
  I, Wanted, Try_, Place: integer;
  List: TOffer;

  function JustShown(N: integer): boolean;
  var
    K: integer;
  begin
    Result := false;
    for K := 0 to High(Before) do
      Result := Result or (Before[K] = N);
  end;

  function Unsung(WithShown: boolean): integer;
  var
    N: integer;
  begin
    Result := 0;
    for N := 0 to High(Songs) do
      if not Songs[N].Used and (WithShown or not JustShown(N)) then
        Inc(Result);
  end;

  function Pick(Any, WithShown: boolean): integer;
  var
    N, Sum, At: integer;

    function Weight(M: integer): integer;
    begin
      Result := 0;
      if Songs[M].Used or (not WithShown and JustShown(M)) or (Known and (Songs[M].Times < KNOWN_TIMES)) or (Bare and not Songs[M].Bare) then
        Exit;
      Result := 1;
      if not Any then
        Result := 1 + Min(10, 2 * Songs[M].Times);
    end;

  begin
    Result := -1;
    Sum := 0;
    for N := 0 to High(Songs) do
      Inc(Sum, Weight(N));
    if Sum = 0 then
      Exit;
    At := Random(Sum);
    for N := 0 to High(Songs) do
    begin
      Dec(At, Weight(N));
      if At < 0 then
        Exit(N);
    end;
  end;

  // Strict 2: another artist and another decade, 1: another artist, 0: another song
  function Fits(N, Strict: integer): boolean;
  var
    K: integer;
  begin
    Result := N >= 0;
    if Result then
      for K := 0 to High(List) do
        Result := Result and (List[K] <> N) and ((Strict < 1) or (Songs[List[K]].Artist <> Songs[N].Artist)) and
          ((Strict < 2) or (Songs[List[K]].Year div 10 <> Songs[N].Year div 10));
  end;

begin
  List := nil;
  Wanted := Min(3, Length(Songs));
  // all were sung: they come again, but not the last one right away, so few songs still change
  if Unsung(true) < Wanted then
  begin
    for I := 0 to High(Songs) do
      Songs[I].Used := (Length(Songs) > 1) and (Songs[I].Index = fLastSong);
    Wanted := Min(Wanted, Unsung(true));
  end;
  for Try_ := 1 to 400 do
  begin
    if Length(List) = Wanted then
      Break;
    if Try_ = 300 then
      Known := false;
    if Try_ = 350 then
      Bare := false; // better a song with its voice than none
    Place := Pick(Length(List) = 2, (Unsung(false) < Wanted) or (Try_ > 250));
    if Fits(Place, 2 - Ord(Try_ > 60) - Ord(Try_ > 150)) then
    begin
      SetLength(List, Length(List) + 1);
      List[High(List)] := Place;
    end;
  end;
  Result := List;
end;

end.
