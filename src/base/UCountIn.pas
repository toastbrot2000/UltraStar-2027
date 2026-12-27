// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

{* UltraStar Deluxe - Karaoke Game
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *}

unit UCountIn;

{*
 * Four clicks in the rhythm of the song after an intro or a long break, the
 * last one is higher and the singing starts one beat after it. For people who
 * cannot see the notes coming, so only while a screen reader is in use.
 * Sounds instead of spoken numbers, because speech starts when it likes.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  USong;

const
  COUNT_CLICKS = 4;
  COUNT_GAP = 6; // seconds without singing that are worth a count-in

type
  // finds the moments for the clicks, without knowing the game
  TCountIn = object
    private
      fStart: real; // the first note that is counted in
      fLeft: integer;
    public
      procedure Clear;
      // Start = when the singing begins again, -1 = no count. Returns which
      // click has to sound now: 4, 3, 2, 1, and 0 = none
      function Click(Now, Start, Beat: real): integer;
  end;

// time between two clicks: the beat of the song, or half or twice of it
function CountBeat(BPM: real): real;
// When singing begins again after a gap of at least COUNT_GAP; -1 = nothing to
// count. Parts = the voices that are sung, bit 0 is the first one.
// First and Last are the beats of the part that is sung in a party or a medley;
// its beginning is always counted in
function NextEntry(Song: TSong; Parts: cardinal; Now: real; First: integer = -MaxInt; Last: integer = MaxInt): real;

// once per frame while somebody sings
procedure CountInTick;
procedure CountInFree;

implementation

uses
  Math,
  SysUtils,
  UCommandLine,
  UIni,
  ULog,
  UMusic,
  UNote,
  UPathUtils,
  USinging;

var
  Count: TCountIn;
  Low_, High_: TSoundEffect;

procedure TCountIn.Clear;
begin
  fStart := -1;
  fLeft := -1;
end;

function TCountIn.Click(Now, Start, Beat: real): integer;
var
  Left: integer;
begin
  Result := 0;
  if (Start < 0) or (Beat <= 0) then
  begin
    Clear;
    Exit;
  end;
  // whole beats until the first note; a click sounds when one of them is over
  Left := Floor((Start - Now) / Beat);
  if (Start = fStart) and (Left = fLeft - 1) and (fLeft >= 1) and (fLeft <= COUNT_CLICKS) then
    Result := fLeft;
  fStart := Start;
  fLeft := Left;
end;

function CountBeat(BPM: real): real;
const
  FASTEST = 0.4; // seconds
begin
  Result := 0;
  if BPM < MIN_BPM then
    Exit;
  Result := 4 * 60 / BPM; // four of the small beats of the file
  while Result < FASTEST do
    Result := Result * 2;
  while Result >= 2 * FASTEST do
    Result := Result / 2;
end;

function NextEntry(Song: TSong; Parts: cardinal; Now: real; First: integer; Last: integer): real;
var
  T, L, N: integer;
  Time, Before: real;
  Found: boolean;
begin
  Result := -1;
  Before := 0; // the beginning of the song
  if First > -MaxInt then
    Before := -COUNT_GAP;
  for T := 0 to High(Song.Tracks) do
  begin
    if (T > 31) or (Parts and (cardinal(1) shl T) = 0) then
      Continue;
    Found := false;
    for L := 0 to High(Song.Tracks[T].Lines) do
    begin
      for N := 0 to High(Song.Tracks[T].Lines[L].Notes) do
        with Song.Tracks[T].Lines[L].Notes[N] do
        begin
          if (StartBeat < First) or (StartBeat >= Last) then
            Continue;
          Time := GetTimeFromBeat(StartBeat, Song);
          if Time > Now then
          begin
            if (Result < 0) or (Time < Result) then
              Result := Time;
            Found := true;
            Break;
          end;
          Before := Max(Before, GetTimeFromBeat(StartBeat + Duration, Song));
        end;
      if Found then
        Break;
    end;
  end;
  if (Result >= 0) and (Result - Before < COUNT_GAP) then
    Result := -1;
end;

procedure Load;
begin
  if Assigned(Low_) then
    Exit;
  Low_ := TSoundEffect.Create(SoundPath.Append('count.wav'));
  High_ := TSoundEffect.Create(SoundPath.Append('count-last.wav'));
end;

procedure CountInTick;
var
  I, N: integer;
  Parts: cardinal;
  Now, Entry: real;
  Sound: TSoundEffect;
begin
  if CurrentSong = nil then
    Exit;
  Parts := 1;
  if CurrentSong.isDuet then
  begin
    Parts := 0;
    for I := 0 to Min(PlayersPlay, Length(Player)) - 1 do
      Parts := Parts or (cardinal(1) shl Player[I].Track);
  end;
  Load;
  // The clock of the lyrics is behind the music by the delay of the speakers.
  // A sound that starts now goes the same way as the music, so it needs the
  // time of the music.
  Now := LyricsState.GetCurrentTime() + Ini.AVDelay / 1000;
  if Singing.Medley then
    Entry := NextEntry(CurrentSong, Parts, Now, CurrentSong.Medley.StartBeat, CurrentSong.Medley.EndBeat)
  else
    Entry := NextEntry(CurrentSong, Parts, Now);
  N := Count.Click(Now, Entry, CountBeat(CurrentSong.BPM));
  if N = 0 then
    Exit;
  Sound := Low_;
  if N = 1 then
    Sound := High_;
  Sound.Volume := Ini.AudioVolume / 100;
  AudioPlayback.PlaySound(Sound);
  if not Params.TestScript.IsUnset then
    Log.LogStatus(Format('Count %d at %.3f', [N, Now]), 'UCountIn');
end;

procedure CountInFree;
begin
  FreeAndNil(Low_);
  FreeAndNil(High_);
end;

initialization
  Count.Clear;

end.
