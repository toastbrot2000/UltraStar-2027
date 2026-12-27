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

unit UReview;

{*
 * Remembers which beats every singer hit, never the voice itself. After the
 * song it finds the best and the weakest line of everybody, and cuts a short film
 * of whole passages. Nothing of this is written to a file, the next song replaces it.
 *
 * The weakest line ("Shaky moment") is in the film on purpose, also with several
 * singers: it is a fun moment to laugh about together. The film never starts by
 * itself, only when somebody presses R on the results or in the party, and it
 * ends on the best moment of all, so the evening goes on with a good one.
 * (Only if nobody sang a single line well enough to count as their best does
 * another passage come last, see Order.)
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UIni,
  UMusic,
  USong;

type
  TBeatState = (bsUnsung, bsSilent, bsMissed, bsHit); // unsung: the song did not get there

  TSungBeat = record
    State: TBeatState;
    Tone: smallint;
  end;

  TSungLine = record
    Track, Index: integer;
    Start, Stop: real;        // seconds in the song
    Share: single;            // points of this line, 0..1
    Heard: single;            // beats with a voice, 0..1
    Golden, GoldenHit: integer;
    Rank: integer;            // 1 = best, -1 = weakest, 0 = neither
  end;
  TSungLines = array of TSungLine;

  TClipKind = (ckBest, ckPerfect, ckGold, ckGood, ckWeak);

  // a passage of the film: a few lines in a row
  TClip = record
    Player: integer;
    First, Last: integer;     // of Lines[Player]
    Start, Stop: real;        // what is sung, seconds in the song
    From, Upto: real;         // what is played
    Share: single;
    Kind: TClipKind;
  end;
  TClips = array of TClip;

const
  CLIP_FADE = 0.8;            // seconds in which one clip turns into the next
  CLIP_INTRO = 1.3;           // the first one begins earlier by this

type

  TReview = class
    private
      fSong: TSong;
      fOn: boolean;           // this song is remembered
      fCrew: integer;
      fBeats: array[0..IMaxPlayerCount-1] of array of TSungBeat;
      procedure Judge(P: integer);
      function Window(P, A, B: integer): TClip;
      function Rate(const C: TClip; Weak: boolean): single;
      function Repeats(const C: TClip): boolean;
      function FindClip(P: integer; Kind: TClipKind; Line: integer; Shortest: real; out Found: TClip): boolean;
      procedure Order;
    public
      Lines: array[0..IMaxPlayerCount-1] of TSungLines;
      Clips: TClips;          // in the order of the film

      procedure Start;        // microphones are on, the song begins
      procedure Clear;        // the song starts again
      procedure Beat(P, N: integer; State: TBeatState; Tone: integer = 0);
      procedure Finish;
      procedure Cut;          // makes the film of what is in Lines
      procedure Drop;         // nobody will look at it

      function Has(Song: TSong): boolean; // there is something to show
      function BeatAt(P, N: integer): TSungBeat;
      function ShareOf(P: integer; From, Upto: real): single;
      function LineAt(P: integer; const C: TClip; T: real): integer; // what to show in this clip, -1 = nothing
      function Text(const L: TSungLine): UTF8String;
      property Crew: integer read fCrew;
  end;

var
  Review: TReview;

implementation

uses
  Math,
  SysUtils,
  UBeatTimer,
  UNote,
  UParty,
  USinging,
  UGraphic,
  ULog,
  USongs;

const
  USUAL = 5;        // seconds of singing in a clip, at least
  SCRAP = 1.2;      // if there is nothing longer
  IDEAL = 8;
  LONGEST = 13;
  HOLE = 2.5;       // a longer pause is never inside of a clip
  FILM = 60;        // seconds, not longer
  ENOUGH = 48;      // no more clips after that
  MEAGRE = 25;      // scraps are better than such a short film

procedure TReview.Start;
begin
  fOn := (Party.Running or not Singing.Medley) and (PlayersPlay <= IMaxPlayerCount);
  fSong := nil;
  if fOn then
    fSong := CurrentSong;
  fCrew := PlayersPlay;
  Clear;
end;

procedure TReview.Clear;
var
  I: integer;
begin
  for I := 0 to High(fBeats) do
  begin
    fBeats[I] := nil;
    Lines[I] := nil;
  end;
  Clips := nil;
end;

procedure TReview.Beat(P, N: integer; State: TBeatState; Tone: integer);
begin
  if not fOn or (N < 0) or (P >= fCrew) then
    Exit;
  if N > High(fBeats[P]) then
    SetLength(fBeats[P], N + 512);
  fBeats[P][N].State := State;
  fBeats[P][N].Tone := Tone;
end;

procedure TReview.Finish;
var
  P: integer;
begin
  if not fOn then
    Exit;
  fOn := false;
  for P := 0 to fCrew - 1 do
    Judge(P);
  Cut;
end;

procedure TReview.Drop;
begin
  if not fOn then
    Exit;
  fOn := false;
  fSong := nil;
end;

function TReview.Text(const L: TSungLine): UTF8String;
var
  I: integer;
begin
  Result := '';
  with fSong.Tracks[L.Track].Lines[L.Index] do
    for I := 0 to High(Notes) do
      Result := Result + StringReplace(Notes[I].Text, '~', '', [rfReplaceAll]);
  Result := Trim(Result);
end;

procedure TReview.Judge(P: integer);
var
  T, I, N, B, Value, Got, Voiced, Reached, Beats, Notes_, Best: integer;
  L: TSungLine;
  Whole: boolean;

  // long enough to be worth a look
  function Fits(I: integer): boolean;
  begin
    Result := (Lines[P][I].Rank = 0) and (Lines[P][I].Stop - Lines[P][I].Start >= 1.2);
  end;

  function Quality(const L: TSungLine): single;
  begin
    Result := L.Share + 0.06 * Min(1, (L.Stop - L.Start) / 5) + 0.05 * Ord(L.GoldenHit > 0);
  end;

begin
  Lines[P] := nil;
  if fSong.isDuet and (fCrew > 1) then
    T := P mod 2
  else
    T := 0;
  if T > High(fSong.Tracks) then
    Exit;
  for I := 0 to High(fSong.Tracks[T].Lines) do
    with fSong.Tracks[T].Lines[I] do
    begin
      L := Default(TSungLine);
      L.Track := T;
      L.Index := I;
      Value := 0;
      Got := 0;
      Voiced := 0;
      Reached := 0;
      Beats := 0;
      Notes_ := 0;
      for N := 0 to High(Notes) do
      begin
        if (Notes[N].NoteType = ntFreestyle) or (Notes[N].Duration <= 0) then
          Continue;
        if Notes_ = 0 then
          L.Start := GetTimeFromBeat(Notes[N].StartBeat, fSong);
        L.Stop := GetTimeFromBeat(Notes[N].StartBeat + Notes[N].Duration, fSong);
        Inc(Notes_);
        Whole := true;
        for B := Notes[N].StartBeat to Notes[N].StartBeat + Notes[N].Duration - 1 do
        begin
          Inc(Beats);
          Inc(Value, ScoreFactor[Notes[N].NoteType]);
          case BeatAt(P, B).State of
            bsHit: Inc(Got, ScoreFactor[Notes[N].NoteType]);
            bsMissed: Inc(Voiced);
          end;
          Reached := Reached + Ord(BeatAt(P, B).State <> bsUnsung);
          Whole := Whole and (BeatAt(P, B).State = bsHit);
          Voiced := Voiced + Ord(BeatAt(P, B).State = bsHit);
        end;
        if Notes[N].NoteType in [ntGolden, ntRapGolden] then
        begin
          Inc(L.Golden);
          L.GoldenHit := L.GoldenHit + Ord(Whole);
        end;
      end;
      if (Value = 0) or (Reached < 0.9 * Beats) then
        Continue;
      L.Share := Got / Value;
      L.Heard := Voiced / Beats;
      SetLength(Lines[P], Length(Lines[P]) + 1);
      Lines[P][High(Lines[P])] := L;
    end;

  Best := -1;
  for I := 0 to High(Lines[P]) do
    if (Lines[P][I].Share >= 0.2) and Fits(I) and ((Best < 0) or (Quality(Lines[P][I]) > Quality(Lines[P][Best]))) then
      Best := I;
  if Best >= 0 then
    Lines[P][Best].Rank := 1;
  // who did not sing a line at all did not sing it badly
  Best := -1;
  for I := 0 to High(Lines[P]) do
    if (Lines[P][I].Heard >= 0.4) and (Lines[P][I].Share < 0.7) and Fits(I) and ((Best < 0) or (Lines[P][I].Share < Lines[P][Best].Share)) then
      Best := I;
  if Best >= 0 then
    Lines[P][Best].Rank := -1;
end;

// ---------------------------------------------------------------- the film

function TReview.Window(P, A, B: integer): TClip;
var
  I: integer;
  Sum, Len: single;
  Before, After: real;
begin
  Result := Default(TClip);
  Result.Player := P;
  Result.First := A;
  Result.Last := B;
  Result.Start := Lines[P][A].Start;
  Result.Stop := Lines[P][B].Stop;
  Sum := 0;
  Len := 0;
  for I := A to B do
  begin
    Sum := Sum + Lines[P][I].Share * (Lines[P][I].Stop - Lines[P][I].Start);
    Len := Len + Lines[P][I].Stop - Lines[P][I].Start;
  end;
  if Len > 0 then
    Result.Share := Sum / Len;
  // the sound comes and goes outside of what is sung
  Before := 9;
  After := 9;
  if A > 0 then
    Before := Result.Start - Lines[P][A - 1].Stop;
  if B < High(Lines[P]) then
    After := Lines[P][B + 1].Start - Result.Stop;
  Result.From := Max(0, Result.Start - EnsureRange(Before, 1.1, 1.8));
  Result.Upto := Result.Stop + EnsureRange(After, 0.9, 1.5);
end;

// ends where the singer breathes, about eight seconds, and good or bad from start to end
function TReview.Rate(const C: TClip; Weak: boolean): single;
var
  Before, After: real;
begin
  Before := 2;
  After := 2;
  if C.First > 0 then
    Before := C.Start - Lines[C.Player][C.First - 1].Stop;
  if C.Last < High(Lines[C.Player]) then
    After := Lines[C.Player][C.Last + 1].Start - C.Stop;
  Result := 3 * C.Share;
  if Weak then
    Result := -Result;
  Result := Result + 0.5 * (EnsureRange(Before, 0, 1.2) + EnsureRange(After, 0, 1.2)) - 0.05 * Abs(C.Stop - C.Start - IDEAL);
end;

// the same moment or the same words are in the film already
function TReview.Repeats(const C: TClip): boolean;
var
  I, K, L, Same: integer;
  Found: boolean;
begin
  Result := false;
  for I := 0 to High(Clips) do
    if (C.Start < Clips[I].Stop + 0.5) and (C.Stop > Clips[I].Start - 0.5) then
      Exit(true);
  Same := 0;
  for K := C.First to C.Last do
  begin
    Found := false;
    for I := 0 to High(Clips) do
      for L := Clips[I].First to Clips[I].Last do
        Found := Found or SameText(Text(Lines[C.Player][K]), Text(Lines[Clips[I].Player][L]));
    Same := Same + Ord(Found);
  end;
  Result := 2 * Same > C.Last - C.First + 1;
end;

// Line < 0: any
function TReview.FindClip(P: integer; Kind: TClipKind; Line: integer; Shortest: real; out Found: TClip): boolean;
var
  A, B, K: integer;
  C: TClip;
  R, Best: single;
  Whole: boolean;
begin
  Result := false;
  Found := Default(TClip);
  Best := 0;
  for A := 0 to High(Lines[P]) do
    for B := A to High(Lines[P]) do
    begin
      if (B > A) and (Lines[P][B].Start - Lines[P][B - 1].Stop > HOLE) then
        Break;
      C := Window(P, A, B);
      if (C.Stop - C.Start > LONGEST) and (B > A) then
        Break;
      if (C.Stop - C.Start < Shortest) or ((Line >= 0) and ((Line < A) or (Line > B))) then
        Continue;
      if (Kind = ckGood) and (C.Share < 0.5) then
        Continue;
      R := Rate(C, Kind = ckWeak);
      if Result and (R <= Best) or Repeats(C) then
        Continue;
      Result := true;
      Best := R;
      Found := C;
    end;
  if not Result then
    Exit;
  Found.Kind := Kind;
  if Kind = ckGood then
  begin
    Whole := true;
    A := 0;
    for K := Found.First to Found.Last do
    begin
      A := A + Lines[P][K].Golden;
      Whole := Whole and (Lines[P][K].Golden = Lines[P][K].GoldenHit);
    end;
    if Found.Share >= 0.97 then
      Found.Kind := ckPerfect
    else if Whole and (A >= 2) then
      Found.Kind := ckGold;
  end;
end;

// The singers take turns, everybody goes forward through the song, and the best
// moment of all is the last one.
procedure TReview.Order;
var
  Old: TClips;
  Used: array of boolean;
  I, N, P, Last, Best, Pick: integer;
  Left: array[0..IMaxPlayerCount-1] of integer;
begin
  if Length(Clips) < 2 then
    Exit;
  Old := Copy(Clips);
  SetLength(Used, Length(Old));
  for P := 0 to High(Left) do
    Left[P] := 0;
  Best := 0;
  for I := 0 to High(Old) do
  begin
    Used[I] := false;
    Inc(Left[Old[I].Player]);
    if (Old[I].Kind = ckBest) and ((Old[Best].Kind <> ckBest) or (Old[I].Share > Old[Best].Share)) then
      Best := I;
  end;
  // from the end to the start
  N := High(Old);
  Pick := Best;
  repeat
    Clips[N] := Old[Pick];
    Used[Pick] := true;
    Last := Old[Pick].Player;
    Dec(Left[Last]);
    Dec(N);
    if N < 0 then
      Break;
    P := -1;
    for I := 0 to fCrew - 1 do
      if (Left[I] > 0) and (I <> Last) and ((P < 0) or (Left[I] >= Left[P])) then
        P := I;
    if P < 0 then
      P := Last;
    Pick := -1;
    for I := 0 to High(Old) do
      if not Used[I] and (Old[I].Player = P) and ((Pick < 0) or (Old[I].Start > Old[Pick].Start)) then
        Pick := I;
  until Pick < 0;
end;

procedure TReview.Cut;
const
  KINDS: array[0..5] of TClipKind = (ckBest, ckWeak, ckGood, ckGood, ckGood, ckGood);
var
  Pass, K, P, I, Line: integer;
  C: TClip;
  Len, Shortest: real;
begin
  Clips := nil;
  Len := CLIP_INTRO;
  for Pass := 1 to 2 do
  begin
    Shortest := IfThen(Pass = 1, USUAL, SCRAP);
    if (Pass = 2) and (Len >= MEAGRE) then
      Break;
    for K := 0 to High(KINDS) do
      for P := 0 to fCrew - 1 do
      begin
        Line := -1;
        for I := 0 to High(Lines[P]) do
          if ((KINDS[K] = ckBest) and (Lines[P][I].Rank = 1)) or ((KINDS[K] = ckWeak) and (Lines[P][I].Rank = -1)) then
            Line := I;
        if (Line < 0) and (KINDS[K] <> ckGood) or (Len >= ENOUGH) or not FindClip(P, KINDS[K], Line, Shortest, C) then
          Continue;
        if (Clips <> nil) and (Len + C.Upto - C.From - CLIP_FADE > FILM) then
          Continue;
        Len := Len + C.Upto - C.From - CLIP_FADE;
        SetLength(Clips, Length(Clips) + 1);
        Clips[High(Clips)] := C;
      end;
  end;
  Order;
  if Clips = nil then
    Exit;
  Clips[0].From := Max(0, Clips[0].From - CLIP_INTRO);
  for I := 0 to High(Clips) do
    Log.LogInfo(Format('%d: singer %d, %.2f to %.2f, %d lines, %d %%', [I + 1, Clips[I].Player + 1, Clips[I].From, Clips[I].Upto,
      Clips[I].Last - Clips[I].First + 1, Round(100 * Clips[I].Share)]), 'TReview');
end;

function TReview.ShareOf(P: integer; From, Upto: real): single;
var
  I: integer;
  Len: real;
begin
  Result := 0;
  Len := 0;
  for I := 0 to High(Lines[P]) do
    with Lines[P][I] do
      if (Start < Upto) and (Stop > From) then
      begin
        Result := Result + Share * (Stop - Start);
        Len := Len + Stop - Start;
      end;
  if Len > 0 then
    Result := Result / Len;
end;

// a line stays until it is over; the next one comes a moment before it is sung
function TReview.LineAt(P: integer; const C: TClip; T: real): integer;
var
  I: integer;
begin
  Result := -1;
  for I := 0 to High(Lines[P]) do
    if (Lines[P][I].Start < C.Stop - 0.05) and (Lines[P][I].Stop > C.Start + 0.05) then
      if (Result < 0) or (T >= Max(Lines[P][Result].Stop, Lines[P][I].Start - 1.2)) then
        Result := I;
end;

function TReview.Has(Song: TSong): boolean;
begin
  Result := not fOn and (fSong <> nil) and (fSong = Song) and (fSong = CurrentSong) and (Clips <> nil);
end;

function TReview.BeatAt(P, N: integer): TSungBeat;
begin
  if (N >= 0) and (N <= High(fBeats[P])) then
    Result := fBeats[P][N]
  else
    Result := Default(TSungBeat);
end;

initialization
  Review := TReview.Create;

finalization
  Review.Free;

end.
