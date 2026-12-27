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

unit USingHud;

{*
 * Everything that lies on top of the video while singing: names, points,
 * notes, lyrics, time bar and the pause menu. See "Singing" in docs/DESIGN.md.
 * The game itself (scores, timing, microphones) is not touched here.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  Types,
  UCommon,
  UIni,
  UMusic,
  URenderer;

type
  TBlock = record
    X1, X2: single; // part of the song, 0..1
    Both: boolean;  // both parts of a duet sing
  end;
  TBlocks = array of TBlock;

  TSlot = record // place of a singer
    X, Y, W: single;
    K: single;      // size of the notes
    Small: boolean; // more than two below each other
  end;

  TLyricPart = record // a syllable
    Text: UTF8String;
    X, W: single;
    Start, Duration: integer;
    Italic: boolean;
  end;
  TLyricParts = array of TLyricPart;

  TPauseView = (pvNone, pvMenu, pvKeys);

  TSingHud = class
    private
      fSongCol, fFocus: TRGB;
      fCover: TTexture;
      fBlocks: array[0..1] of TBlocks;
      fT0, fT1: real;                // start and end of the song or medley part
      fBlocksGap: real;              // the blocks were calculated for this gap
      fFirstNote: real;              // time of the very first note

      fLine: array[0..1] of integer; // line on screen and since when
      fLineTime: array[0..1] of cardinal;

      fShown, fFrom: array[0..IMaxPlayerCount-1] of integer;   // points on screen
      fCountTime: array[0..IMaxPlayerCount-1] of cardinal;
      fGoal: array[0..IMaxPlayerCount-1] of integer;
      fNext: array[0..IMaxPlayerCount-1] of integer;           // will be the goal when the word for the line goes
      fRating: array[0..IMaxPlayerCount-1] of integer;
      fRatingTime: array[0..IMaxPlayerCount-1] of cardinal;    // 0 = none
      fPerfectTime: array[0..IMaxPlayerCount-1] of cardinal;

      fMicState: TBooleanDynArray;   // a microphone is set up
      fMicHeard: array[0..IMaxPlayerCount-1] of cardinal;      // last sound
      fMicCheck: cardinal;

      fNow: cardinal;
      fStep: single;                 // seconds since the last picture
      fBackup: single;               // earn your backup: the bar as shown

      fView: TPauseView;
      fResume: boolean; // sing on after the key list
      fMenuSel: integer;
      fGrow: array[0..6] of single;

      function Duo: boolean;
      function TrackOf(P: integer): integer;
      function ColorOf(P: integer): TRGB;
      function FaceOf(P: integer): TTexture;
      function Slot(P: integer): TSlot;
      function NoteColumn(const L: TLine; Beat, W: real): single;

      procedure BuildBlocks;
      procedure FindSongColor;
      procedure CheckMics;
      procedure SetGoal(P: integer);

      procedure DrawShade;
      procedure DrawNotes(P: integer);
      procedure DrawPlayer(P: integer);
      function MeasureLine(const L: TLine; Style: integer; Size: single; out Parts: TLyricParts): single;
      procedure DrawLyricLine(Track, Index: integer; X, Y, MaxW, Size: single; Align: TAlignment;
                  Weight: integer; Alpha: single; Current: boolean);
      procedure DrawLyrics;
      procedure DrawTimeBar;
      procedure DrawIntro;
      procedure DrawParty;
      procedure DrawChip(X, Y: single; Alpha: single);
      procedure DrawPause;
      procedure DrawMenu;

      function MenuCount: integer;
      function MenuItem(I: integer): integer;
      function MenuText(Item: integer): UTF8String;
      procedure CloseKeys;
      procedure MenuRun;
    public
      Skipped: boolean;  // count the last seconds before the next line

      constructor Create;
      destructor Destroy; override;

      function NextStart: real; // time of the next first note of a line, -1 = a line is being sung
      procedure SongLoaded;
      procedure Restarted;
      procedure LineDone(P, Rating: integer; Perfect: boolean);
      procedure ShowKeys(Resume: boolean); // the song has to be paused
      procedure Paused(On_: boolean);

      procedure Draw;
      // keys while paused, true = used
      function ParseKey(Key: cardinal): boolean;
      function ParseMouse(X, Y: real; Click: boolean): boolean;
      property Focus: TRGB read fFocus;
      property SongColor: TRGB read fSongCol;
  end;

implementation

uses
  UJoystick,
  UScreenKeys,
  UUIScreen,
  sdl2,
  Math,
  SysUtils,
  UProfiles,
  UBeatTimer,
  UCanvas,
  UDisplay,
  UGraphic,
  UImage,
  ULanguage,
  ULog,
  UNote,
  UParty,
  UPartyRules,
  UPath,
  URecord,
  UScreenSingController,
  USong,
  USinging,
  USongs,
  UText;

const
  RATING_HOLD = 1700;  // ms the word for a line stays
  RATING_OUT  = 300;
  COUNT_TIME  = 900;   // ms the points count up
  BURST       = 0.9;   // s the stars of a note stay
  GOLDEN      = $ffd44a;


  miContinue = 0;
  miRestart  = 1;
  miTiming   = 2;
  miVocals   = 3;
  miFinish   = 4;
  miOther    = 5;
  miKeys     = 6;

function Tr(const ID: string): UTF8String;
begin
  Result := Language.Translate(ID);
end;

function Thousands(N: integer): UTF8String;
begin
  Result := IntToStr(N);
  if N >= 1000 then
    Insert(Tr('HUD_THOUSANDS'), Result, Length(Result) - 2);
end;

function Clock(Seconds: real): UTF8String;
var
  S: integer;
begin
  S := Max(0, Trunc(Seconds));
  Result := Format('%d:%.2d', [S div 60, S mod 60]);
end;

const
  RATING_TEXTS: array[0..8] of string = ('POPUP_AWFUL', 'POPUP_AWFUL', 'POPUP_POOR', 'POPUP_BAD', 'POPUP_NOTBAD',
    'POPUP_GOOD', 'POPUP_GREAT', 'POPUP_AWESOME', 'POPUP_PERFECT');

constructor TSingHud.Create;
begin
  inherited;
  fSongCol := RGB($4a78b0);
  fFocus := Readable(fSongCol);
end;

destructor TSingHud.Destroy;
begin
  fCover.Free;
  inherited;
end;

function TSingHud.Duo: boolean;
begin
  Result := CurrentSong.isDuet and (PlayersPlay <> 1) and (Length(CurrentSong.Tracks) > 1);
end;

function TSingHud.TrackOf(P: integer): integer;
begin
  if Duo then
    Result := P mod 2
  else
    Result := 0;
end;

function TSingHud.ColorOf(P: integer): TRGB;
begin
  Result := GetPlayerColor(Ini.PlayerColor[P]);
end;

function TSingHud.FaceOf(P: integer): TTexture;
begin
  Result := nil;
  if Party.Running then
    Result := Party.FaceOf(P).Texture
  else if Assigned(Singers[P]) then
    Result := Singers[P].Texture;
end;

// 1 to 3 singers below each other, more than 3 in two columns
function TSingHud.Slot(P: integer): TSlot;
var
  Crew, Cols, Rows: integer;
begin
  Crew := PlayersPlay;
  if Crew > 3 then
    Cols := 2
  else
    Cols := 1;
  Rows := Max(2, (Crew + Cols - 1) div Cols);
  Result.W := (UIW - 2 * UIEdge - (Cols - 1) * 72) / Cols;
  Result.X := UIEdge + (P div Rows) * (Result.W + 72);
  Result.Small := Crew > 2;
  if Rows > 2 then
  begin
    Result.Y := 52 + (P mod Rows) * 206;
    Result.K := 0.62;
  end
  else
  begin
    Result.Y := 52 + (P mod Rows) * 318;
    Result.K := 1;
  end;
end;

function TSingHud.NextStart: real;
var
  T, N: integer;
  Time, Now: real;
begin
  Result := -1;
  Now := LyricsState.GetCurrentTime();
  for T := 0 to Ord(Duo) do
  begin
    N := CurrentSong.Tracks[T].CurrentLine;
    if (N > High(CurrentSong.Tracks[T].Lines)) or (Length(CurrentSong.Tracks[T].Lines[N].Notes) = 0) then
      Continue;
    Time := GetTimeFromBeat(CurrentSong.Tracks[T].Lines[N].Notes[0].StartBeat);
    if Time <= Now then
    begin
      // somebody sings this line right now, or it is over
      with CurrentSong.Tracks[T].Lines[N] do
        if GetTimeFromBeat(Notes[High(Notes)].StartBeat + Notes[High(Notes)].Duration) > Now then
          Exit(-1);
    end
    else if (Result < 0) or (Time < Result) then
      Result := Time;
  end;
end;

// ---------------------------------------------------------------- song

// song color: strongest hue of the cover, weighted by saturation and brightness
procedure TSingHud.FindSongColor;
var
  Cover: PSDL_Surface;
  Bins: array[0..17] of array[0..3] of double;
  X, Y, I, Best: integer;
  R, G, B: byte;
  Mx, Mn, C, H, W, F: double;
  Pixel: cardinal;
  P: PByte;
  Cols: array[0..2] of double;
begin
  fSongCol := RGB($4a78b0);
  if not CurrentSong.Cover.IsSet then
    Exit;
  Cover := LoadImage(CurrentSong.Path.Append(CurrentSong.Cover));
  if Cover = nil then
    Exit;
  ScaleImage(Cover, 16, 16);
  FillChar(Bins, SizeOf(Bins), 0);
  if (Cover^.w = 16) and (Cover^.h = 16) and (Cover^.format^.BytesPerPixel >= 3) then
    for Y := 0 to 15 do
      for X := 0 to 15 do
      begin
        P := PByte(Cover^.pixels) + Y * Cover^.pitch + X * Cover^.format^.BytesPerPixel;
        Pixel := 0;
        Move(P^, Pixel, Cover^.format^.BytesPerPixel);
        SDL_GetRGB(Pixel, Cover^.format, @R, @G, @B);
        Mx := Max(R, Max(G, B));
        Mn := Min(R, Min(G, B));
        C := Mx - Mn;
        if (C < 28) or (Mx < 50) then
          Continue;
        if Mx = R then
          H := (G - B) / C + 6
        else if Mx = G then
          H := (B - R) / C + 2
        else
          H := (R - G) / C + 4;
        W := C * C / Mx;
        I := Floor(H * 3) mod 18;
        Bins[I][0] := Bins[I][0] + R * W;
        Bins[I][1] := Bins[I][1] + G * W;
        Bins[I][2] := Bins[I][2] + B * W;
        Bins[I][3] := Bins[I][3] + W;
      end;
  SDL_FreeSurface(Cover);

  Best := 0;
  for I := 1 to High(Bins) do
    if Bins[I][3] > Bins[Best][3] then
      Best := I;
  if Bins[Best][3] < 400 then
    Exit;
  for I := 0 to 2 do
    Cols[I] := Bins[Best][I] / Bins[Best][3];
  F := Min(1.9, 205 / Max(Cols[0], Max(Cols[1], Cols[2])));
  fSongCol.R := Min(1, Cols[0] * F / 255);
  fSongCol.G := Min(1, Cols[1] * F / 255);
  fSongCol.B := Min(1, Cols[2] * F / 255);
end;

// the parts of the song with singing; lines with a short pause between them belong together
procedure TSingHud.BuildBlocks;
var
  Raw: array[0..1] of TBlocks;
  T, I, N, Last: integer;
  Len, Gap, A, B, Least, X, F, G: real;
  O: ^TBlock;

  procedure Add(var List: TBlocks; X1, X2: real; Both: boolean);
  begin
    SetLength(List, Length(List) + 1);
    List[High(List)].X1 := X1;
    List[High(List)].X2 := X2;
    List[High(List)].Both := Both;
  end;

begin
  fBlocksGap := CurrentSong.GAP;
  if Singing.Medley then
  begin
    fT0 := ScreenSing.MedleyStart;
    fT1 := ScreenSing.MedleyEnd;
  end
  else
  begin
    fT0 := 0;
    fT1 := LyricsState.TotalTime;
  end;
  Len := Max(1, fT1 - fT0);
  if Duo then
    Gap := 1.2 / Len
  else
    Gap := 3 / Len;

  fFirstNote := MaxInt;
  for T := 0 to 1 do
  begin
    fBlocks[T] := nil;
    Raw[T] := nil;
    if (T > Ord(Duo)) or (T > High(CurrentSong.Tracks)) then
      Continue;
    for N := 0 to High(CurrentSong.Tracks[T].Lines) do
      with CurrentSong.Tracks[T].Lines[N] do
      begin
        if Length(Notes) = 0 then
          Continue;
        Last := High(Notes);
        A := GetTimeFromBeat(Notes[0].StartBeat);
        B := (GetTimeFromBeat(Notes[Last].StartBeat + Notes[Last].Duration) - fT0) / Len;
        if not Singing.Medley or (Notes[0].StartBeat >= CurrentSong.Medley.StartBeat) then
          fFirstNote := Min(fFirstNote, A);
        A := (A - fT0) / Len;
        if (B <= 0) or (A >= 1) then
          Continue;
        A := Max(0, A);
        B := Min(1, B);
        if (Raw[T] <> nil) and (A - Raw[T][High(Raw[T])].X2 < Gap) then
          Raw[T][High(Raw[T])].X2 := Max(Raw[T][High(Raw[T])].X2, B)
        else
          Add(Raw[T], A, B, false);
      end;
  end;

  if not Duo then
  begin
    fBlocks[0] := Raw[0];
    Exit;
  end;

  // duet: cut the blocks where the other part starts or ends
  Least := 0.6 / Len;
  for T := 0 to 1 do
    for N := 0 to High(Raw[T]) do
    begin
      X := Raw[T][N].X1;
      B := Raw[T][N].X2;
      for I := 0 to High(Raw[1 - T]) do
      begin
        O := @Raw[1 - T][I];
        F := Max(X, O^.X1);
        G := Min(B, O^.X2);
        if G - F < Least then
          Continue;
        if F - X >= Least then
          Add(fBlocks[T], X, F, false)
        else
          F := X;
        Add(fBlocks[T], F, G, true);
        X := G;
      end;
      if (B - X >= Least) or (X = Raw[T][N].X1) then
        Add(fBlocks[T], X, B, false)
      else
        fBlocks[T][High(fBlocks[T])].X2 := B;
    end;
end;

procedure TSingHud.SongLoaded;
begin
  FreeAndNil(fCover);
  if CurrentSong.Cover.IsSet and CurrentSong.Path.Append(CurrentSong.Cover).IsFile then
    try
      fCover := Renderer.LoadTexture(CurrentSong.Path.Append(CurrentSong.Cover));
    except
      fCover := nil;
    end;
  FindSongColor;
  fFocus := Readable(fSongCol);
  Restarted;
  BuildBlocks;
  fView := pvNone;
  fMicCheck := 0;
end;

procedure TSingHud.Restarted;
var
  I: integer;
begin
  for I := 0 to High(fShown) do
  begin
    fShown[I] := 0;
    fFrom[I] := 0;
    fGoal[I] := 0;
    fNext[I] := 0;
    fCountTime[I] := 0;
    fRatingTime[I] := 0;
    fPerfectTime[I] := 0;
    fMicHeard[I] := SDL_GetTicks;
  end;
  fBackup := 1;
  fLine[0] := -1;
  fLine[1] := -1;
  Skipped := false;
end;

procedure TSingHud.SetGoal(P: integer);
begin
  if fNext[P] = fGoal[P] then
    Exit;
  fFrom[P] := fShown[P];
  fGoal[P] := fNext[P];
  fCountTime[P] := fNow;
end;

procedure TSingHud.LineDone(P, Rating: integer; Perfect: boolean);
begin
  SetGoal(P); // of the line before
  fNext[P] := Player[P].ScoreTotalInt + Party.Bonus(P);
  fRating[P] := EnsureRange(Rating, 0, 8);
  fRatingTime[P] := SDL_GetTicks;
  // nobody is rated without a microphone
  if (P > High(fMicState)) or not fMicState[P] then
    fRatingTime[P] := 0
  else
    Party.LineRated(P, Rating);
  // at a party nobody reads "awful" next to a name
  if Party.Running and (Rating < 5) then
    fRatingTime[P] := 0;
  if Perfect then
    fPerfectTime[P] := SDL_GetTicks;
end;

procedure TSingHud.Paused(On_: boolean);
var
  I: integer;
begin
  if On_ then
    fView := pvMenu
  else
    fView := pvNone;
  fMenuSel := 0;
  for I := 0 to High(fGrow) do
    fGrow[I] := Ord(I = 0);
end;

procedure TSingHud.CheckMics;
var
  I: integer;
begin
  if (fNow - fMicCheck < 250) and (fMicCheck <> 0) then
    Exit;
  fMicCheck := fNow;
  AudioInputProcessor.WatchMics;
  AudioInputProcessor.CheckPlayersConfig(PlayersPlay, fMicState);
  for I := 0 to High(fMicState) do
    if TestSinging then
      fMicState[I] := true;
  for I := 0 to Min(PlayersPlay - 1, High(AudioInputProcessor.Sound)) do
    if TestSinging or ScreenSing.Paused or (AudioInputProcessor.Sound[I].MaxSampleVolume > 0.002) then
      fMicHeard[I] := fNow;
end;

// ---------------------------------------------------------------- drawing

// for people who get dizzy
function Moving: boolean;
begin
  Result := not Ini.Calm;
end;

procedure TSingHud.Draw;
var
  P, T, N: integer;
  Last: cardinal;
begin
  Last := fNow;
  fNow := SDL_GetTicks;
  if Party.Running then
    Party.Tick(LyricsState.GetCurrentTime());
  fStep := Min(0.1, (fNow - Last) / 1000);
  if fBlocksGap <> CurrentSong.GAP then
    BuildBlocks;
  CheckMics;

  for T := 0 to Ord(Duo) do
  begin
    N := CurrentSong.Tracks[T].CurrentLine;
    if fLine[T] <> N then
    begin
      fLine[T] := N;
      fLineTime[T] := fNow;
    end;
  end;

  BeginUI;
  try
    if ScreenSing.Paused and (fView = pvMenu) then
      DrawPause
    else if ScreenSing.Paused and (fView = pvKeys) then
    begin
      Box(-2, -2, UIW + 4, UIH + 4, 0, Black, 0.86);
      TextMid(Tr('HUD_KEYS'), UIEdge, 100, 72, wtBlack, White);
      DrawKeyList;
      TextMid(Tr('UI_BACK'), UIW - UIEdge, 1030, 28, wtLabel, White, 1, alRight);
      Cap('Esc', pbEast, UIW - UIEdge - TextW(Tr('UI_BACK'), 28) - 14 - CapW('Esc', pbEast), 1030);
    end
    else
    begin
      DrawShade;
      for P := 0 to PlayersPlay - 1 do
        begin
          DrawNotes(P);
          DrawPlayer(P);
        end;
      if ScreenSing.LyricsVisible then
        DrawLyrics;
      DrawIntro;
      DrawTimeBar;
      if Party.Running then
        DrawParty;
    end;
  finally
    EndUI;
  end;
end;

// one even shade, darker behind the lyrics; with one singer the middle stays open
procedure TSingHud.DrawShade;
const
  Top = 0.46;
begin
  if PlayersPlay = 1 then
  begin
    FadeBox(0, 0.34 * UIH, Top, Top);
    FadeBox(0.34 * UIH, 0.48 * UIH, Top, 0.12);
    FadeBox(0.48 * UIH, 0.54 * UIH, 0.12, 0.12);
    FadeBox(0.54 * UIH, 0.76 * UIH, 0.12, 0.8);
  end
  else
  begin
    FadeBox(0, 0.62 * UIH, Top, Top);
    FadeBox(0.62 * UIH, 0.76 * UIH, Top, 0.8);
  end;
  FadeBox(0.76 * UIH, UIH, 0.8, 0.9);
end;

function TSingHud.NoteColumn(const L: TLine; Beat, W: real): single;
var
  Len: real;
begin
  if L.HasLength(Len) and (Len > 0) then
    Result := (Beat - L.Notes[0].StartBeat) * W / Len
  else
    Result := 0;
end;

procedure TSingHud.DrawNotes(P: integer);
var
  S: TSlot;
  L: PLine;
  I, N, Low_, High_: integer;
  Top, H, Space, Step, Offset, X1, X2, Y, A, Age, Size, Miss, Front, DoneBeat: single;
  Col, NoteCol: TRGB;
  Box_: TShape;
  Gold, Rap: boolean;

  function NoteY(Tone: real): single;
  begin
    Result := Top + Space - Offset - (Tone - Low_) * Step;
  end;

  function NoteShape(N: integer; const C: TRGB; Alpha: single): TShape;
  var
    X, Right: single;
  begin
    X := NoteColumn(L^, L^.Notes[N].StartBeat, S.W);
    Right := NoteColumn(L^, L^.Notes[N].StartBeat + L^.Notes[N].Duration, S.W);
    if L^.Notes[N].NoteType in [ntRap, ntRapGolden] then
      Result := Shape(S.X + X + 2, NoteY(L^.Notes[N].Tone), Max(6, Right - X - 4), H, 6, C, Alpha)
    else
      Result := Shape(S.X + X + 2, NoteY(L^.Notes[N].Tone), Max(6, Right - X - 4), H, H / 2, C, Alpha);
  end;

  function IsGold(T: TNoteType): boolean;
  begin
    Result := T in [ntGolden, ntRapGolden];
  end;

begin
  with CurrentSong.Tracks[TrackOf(P)] do
  begin
    if CurrentLine > System.High(Lines) then
      Exit;
    L := @Lines[CurrentLine];
  end;
  if Length(L^.Notes) = 0 then
    Exit;

  S := Slot(P);
  Col := ColorOf(P);
  H := 34 * (S.K + 1) / 2;
  if S.K < 1 then
    Top := S.Y + 84
  else
    Top := S.Y + 108;
  Space := 170 * S.K - H;

  // the line fills the height, but steps never get larger than a note is thick
  Low_ := MaxInt;
  High_ := -MaxInt;
  for I := 0 to High(L^.Notes) do
    if L^.Notes[I].NoteType <> ntFreestyle then
    begin
      Low_ := Min(Low_, L^.Notes[I].Tone);
      High_ := Max(High_, L^.Notes[I].Tone);
    end;
  if Low_ > High_ then
    Exit;
  Step := Min(13.5 * S.K, Space / Max(1, High_ - Low_));
  Offset := (Space - (High_ - Low_) * Step) / 2;
  A := EaseOut((fNow - fLineTime[TrackOf(P)]) / 200);

  // the notes of the song
  if ScreenSing.NotesVisible then
    for N := 0 to High(L^.Notes) do
    begin
      if L^.Notes[N].NoteType = ntFreestyle then
        Continue;
      Gold := IsGold(L^.Notes[N].NoteType);
      Rap := L^.Notes[N].NoteType in [ntRap, ntRapGolden];
      if Gold then
        Box_ := NoteShape(N, RGB($ffcd3c), 0.68 * A)
      else
        Box_ := NoteShape(N, White, 0.46 * A);
      if Rap then
        Box_.Stripes := 16;
      BoxShadow(Box_.X, Box_.Y + 2, Box_.W, Box_.H, Box_.Radius, 14, 0.35 * A);
      Renderer.DrawShape(Box_);
    end;

  DoneBeat := LyricsState.MidBeatD;
  if P <= High(Player) then
    for I := 0 to Min(Player[P].HighNote, High(Player[P].Note)) do
      with Player[P].Note[I] do
      begin
        X1 := NoteColumn(L^, Start, S.W);
        Front := Min(Start + Duration, Max(Start, DoneBeat));
        X2 := NoteColumn(L^, Front, S.W);

        // the note this belongs to
        N := 0;
        while (N < High(L^.Notes)) and (Start >= L^.Notes[N].StartBeat + L^.Notes[N].Duration) do
          Inc(N);
        Gold := IsGold(L^.Notes[N].NoteType);
        Rap := L^.Notes[N].NoteType in [ntRap, ntRapGolden];
        NoteCol := Col;
        if Gold then
          NoteCol := RGB(GOLDEN);

        if Hit then
        begin
          // the note fills with color
          Box_ := NoteShape(N, NoteCol, A);
          Box_.Clip := true;
          Box_.ClipX1 := S.X + X1;
          if Start <= L^.Notes[N].StartBeat then
            Box_.ClipX1 := Box_.X - 2;
          Box_.ClipX2 := S.X + X2;
          if Front >= L^.Notes[N].StartBeat + L^.Notes[N].Duration then
            Box_.ClipX2 := Box_.X + Box_.W + 2;
          Box_.ClipY1 := 0;
          Box_.ClipY2 := UIH;
          if Rap then
            Box_.Stripes := 16;
          // after a perfect line a light runs through the notes once
          if Moving and (fPerfectTime[P] <> 0) and (fNow - fPerfectTime[P] < 1100) then
          begin
            Box_.ShineW := 90;
            Box_.ShineX := S.X - 100 + (S.W + 200) * (fNow - fPerfectTime[P]) / 1000;
            Box_.Shine := 0.8;
          end;
          Renderer.DrawShape(Box_);

          if Moving then
          begin
            // stars on a note that was hit from start to end, right after it
            Age := (DoneBeat - (Start + Duration)) * 60 / Max(1, CurrentSong.BPM);
            if Perfect and (Age >= 0) and (Age < BURST) then
            begin
              Size := Sin(Pi * Power(Age / BURST, 0.6));
              if not Gold then
                NoteCol := White
              else
                NoteCol := RGB($ffe9a3);
              Star(Box_.X + Box_.W * 0.12, Box_.Y - 4, 18 * Size * S.K, NoteCol, Size);
              Star(Box_.X + Box_.W * 0.6, Box_.Y + H + 3, 16 * Size * S.K, NoteCol, Size);
              Star(Box_.X + Box_.W * 0.98, Box_.Y, 34 * Size * S.K, NoteCol, Size);
            end
            // a golden note sparkles while it is sung
            else if Gold and (Front < Start + Duration + 0.01) and (DoneBeat <= Start + Duration) then
              Star(S.X + X2, Box_.Y + H / 2, (30 + 8 * Sin(fNow / 70)) * S.K, RGB($fff3c9), 1);
          end;
        end
        else if X2 - X1 > 1 then
        begin
          // sung too high or too low: thin bar on its own height
          Miss := (L^.Notes[N].Tone - Tone) * Step;
          if Tone > L^.Notes[N].Tone then
            Miss := Min(Miss, -(H / 2 + 14 * S.K))
          else
            Miss := Max(Miss, H / 2 + 14 * S.K);
          Y := EnsureRange(NoteY(L^.Notes[N].Tone) + H / 2 + Miss, Top - 14 * S.K, Top + Space + H + 14 * S.K);
          Size := 12 * (S.K + 1) / 2;
          Box(S.X + X1 + 1, Y - Size / 2, Max(Size, X2 - X1 - 2), Size, Size / 2, Col, A);
        end;
      end;

  // a star marks golden notes still to come
  if ScreenSing.NotesVisible then
    for N := 0 to High(L^.Notes) do
      if IsGold(L^.Notes[N].NoteType) and (L^.Notes[N].StartBeat > DoneBeat) then
      begin
        Box_ := NoteShape(N, White, 1);
        Star(Box_.X + Box_.W - 4, Box_.Y + 3, 20, RGB($ffe9a3), A);
      end;
end;

procedure TSingHud.DrawPlayer(P: integer);
var
  S: TSlot;
  Size, Type_, Gap, X, MidY, PtSize, Right, Age, A, Shift, WordSize, NameW: single;
  Name, Mic, Word_: UTF8String;
  Before, Missing, Silent: boolean;
  Crew: integer;
begin
  S := Slot(P);
  Crew := PlayersPlay;
  Missing := (P > High(fMicState)) or not fMicState[P];
  Silent := not Missing and (fNow - fMicHeard[P] > 6000);
  Before := LyricsState.GetCurrentTime() < fFirstNote;

  // points: the word for the line first, then it moves into the points
  if (fRatingTime[P] = 0) or (fNow - fRatingTime[P] > RATING_HOLD) then
    SetGoal(P);
  if Party.RaceWinner < 0 then // nothing counts after the race
    fShown[P] := Round(fFrom[P] + (fGoal[P] - fFrom[P]) * EaseOut((fNow - fCountTime[P]) / COUNT_TIME));

  PtSize := 72;
  WordSize := 42;
  Gap := 30;
  if Crew > 3 then
  begin
    PtSize := 54;
    WordSize := 28;
    Gap := 14;
  end
  else if S.Small then
  begin
    PtSize := 60;
    WordSize := 34;
    Gap := 20;
  end;

  begin
    Right := S.X + S.W;
    MidY := S.Y + 4 + PtSize / 2;
    TextMid(Thousands(fShown[P]), Right, MidY, PtSize, wtBlack, White, 1, alRight, 0.8);
    X := Right - TextW(Thousands(fShown[P]), PtSize, wtBlack) - Gap;

    if fRatingTime[P] <> 0 then
    begin
      Age := fNow - fRatingTime[P];
      A := EaseOut(Age / 320);
      Shift := 0;
      if Age > RATING_HOLD then
      begin
        Shift := Limit01((Age - RATING_HOLD) / RATING_OUT);
        A := 1 - Shift;
        Shift := Shift * Shift * Gap;
      end;
      Word_ := Tr(RATING_TEXTS[fRating[P]]);
      if fRating[P] >= 5 then
        TextAt(Word_, X + Shift, MidY + PtSize * 0.343 + 18 * (1 - EaseOut(Age / 320)), WordSize, wtBold, White, A, alRight, 0.8)
      else
        TextAt(Word_, X + Shift, MidY + PtSize * 0.343 + 18 * (1 - EaseOut(Age / 320)), WordSize, wtLabel, White, A * 0.85, alRight, 0.8);
      if Age > RATING_HOLD + RATING_OUT then
        fRatingTime[P] := 0;
    end;

  end;

  begin
    Size := IfThen(S.Small, 60, 72);
    Type_ := IfThen(S.Small, 32, 36);
    Gap := 20;
    NameW := IfThen(Party.Running, 420, 820);
    if Crew > 3 then
    begin
      Gap := 12;
      NameW := S.W * 0.22;
    end
    else if S.Small then
      Gap := 16;
    MidY := S.Y + Size / 2;
    Name := ScreenSing.PlayerNames[P + 1];
    Portrait(FaceOf(P), FaceName(Name), S.X, S.Y, Size, ColorOf(P));
    X := S.X + Size + Gap;
    Name := FitText(Name, NameW, Type_, wtBold);
    TextMid(Name, X, MidY, Type_, wtBold, White, 1, alLeft, 0.8);
    X := X + TextW(Name, Type_, wtBold) + Gap;

    // after two alike came back the singer sees which one reacts to them
    if AudioInputProcessor.MicGuessed(P) and (P <= High(AudioInputProcessor.Sound)) then
      MicIcon(X, MidY - 13, 26, P, 0.3 + 0.7 * Limit01(AudioInputProcessor.Sound[P].MaxSampleVolume * 4))
    else
      MicIcon(X, MidY - 13, 26, P);
    X := X + 36;
    Mic := IntToStr(P + 1);
    if Missing then
      Mic := Format(Tr('HUD_MIC_MISSING'), [P + 1])
    else if AudioInputProcessor.MicLost(P) then
      Mic := Format(Tr('HUD_MIC_LOST'), [P + 1])
    else if AudioInputProcessor.MicGuessed(P) then
      Mic := Format(Tr('HUD_MIC_CHECK'), [P + 1])
    else if Silent then
      Mic := Format(Tr('HUD_MIC_SILENT'), [P + 1])
    else if Before and (Crew <= 3) then
      Mic := Format(Tr('HUD_MIC'), [P + 1]);
    TextMid(Mic, X, MidY, 28, wtLabel, White, 1, alLeft, 0.8);
  end;
end;

// ---------------------------------------------------------------- lyrics

procedure UseLyricFont(Style: integer; Size: single; Italic: boolean);
begin
  SetFont(GUIFamily, Style);
  ResetFont;
  SetFontSize(Size * 1.088);
  if Italic then
    SetFontItalic(true);
end;

// splits a line into syllables, result: width of the line
function TSingHud.MeasureLine(const L: TLine; Style: integer; Size: single; out Parts: TLyricParts): single;
var
  I, Last: integer;
  Text, Core: UTF8String;
begin
  Parts := nil;
  for I := 0 to High(L.Notes) do
  begin
    // "~" means that the syllable before goes on, nobody needs to read that
    Text := StringReplace(L.Notes[I].Text, '~', '', [rfReplaceAll]);
    Core := Trim(Text);
    Last := High(Parts);
    if (Core = '') and (Last >= 0) then
    begin
      Parts[Last].Text := Parts[Last].Text + Text;
      Parts[Last].Duration := L.Notes[I].StartBeat + L.Notes[I].Duration - Parts[Last].Start;
      Continue;
    end;
    SetLength(Parts, Last + 2);
    Inc(Last);
    Parts[Last].Text := Text;
    Parts[Last].Start := L.Notes[I].StartBeat;
    Parts[Last].Duration := L.Notes[I].Duration;
    Parts[Last].Italic := L.Notes[I].NoteType = ntFreestyle;
  end;
  Result := 0;
  for I := 0 to High(Parts) do
  begin
    if I = 0 then
      Parts[I].Text := TrimLeft(Parts[I].Text);
    if I = High(Parts) then
      Parts[I].Text := TrimRight(Parts[I].Text);
    // without italics, they make every syllable wider and leave gaps in words
    UseLyricFont(Style, Size, false);
    Parts[I].X := Result;
    Parts[I].W := TextWidth(Parts[I].Text);
    Result := Result + Parts[I].W;
  end;
  ResetFont;
end;

// Draws one line. X is the left side, the middle or the right side, Y the
// baseline. Size is reduced until the line fits into MaxW.
procedure TSingHud.DrawLyricLine(Track, Index: integer; X, Y, MaxW, Size: single; Align: TAlignment;
  Weight: integer; Alpha: single; Current: boolean);
var
  L: PLine;
  Parts: TLyricParts;
  I, Cur: integer;
  Total, Fill, Progress, Beat, Scale: single;
  Style: integer;

  procedure Print(N: integer; const C: TRGB; DX, DY, S, A: single);
  begin
    UseLyricFont(Style, S, Parts[N].Italic);
    SetFontColor(C.R, C.G, C.B, A);
    SetFontPos(Parts[N].X + DX, Y + DY - Fonts[GUIFamily][Style].Font.Ascender);
    PrintText(Parts[N].Text);
  end;

  procedure PrintAll(const C: TRGB; DX, DY, A: single);
  var
    N: integer;
  begin
    for N := 0 to High(Parts) do
      Print(N, C, DX, DY, Size, A);
  end;

  procedure DrawBlanks;
  var
    N, M: integer;
    X1, X2, Space, Stop, Done, Beat: single;
  begin
    Beat := LyricsState.MidBeat;
    Space := Size * 0.22;
    N := 0;
    while N <= High(Parts) do
    begin
      M := N;
      while (M < High(Parts)) and (Copy(Parts[M].Text, Length(Parts[M].Text), 1) <> ' ') and (Copy(Parts[M + 1].Text, 1, 1) <> ' ') do
        Inc(M);
      X1 := Parts[N].X + Space / 2;
      X2 := Max(X1 + Space, Parts[M].X + Parts[M].W - Space / 2);
      Stop := Parts[M].Start + Parts[M].Duration;
      Done := 0;
      if Current then
        Done := Limit01((Beat - Parts[N].Start) / Max(1, Stop - Parts[N].Start));
      BoxShadow(X1, Y - Size * 0.16, X2 - X1, Size * 0.16, Size * 0.08, 12, 0.5 * Alpha);
      Box(X1, Y - Size * 0.16, X2 - X1, Size * 0.16, Size * 0.08, White, 0.45 * Alpha);
      if Done > 0 then
        Box(X1, Y - Size * 0.16, Max(Size * 0.16, (X2 - X1) * Done), Size * 0.16, Size * 0.08, fFocus, Alpha);
      N := M + 1;
    end;
  end;

begin
  if (Index < 0) or (Index > High(CurrentSong.Tracks[Track].Lines)) then
    Exit;
  L := @CurrentSong.Tracks[Track].Lines[Index];
  if Length(L^.Notes) = 0 then
    Exit;

  Style := IfThen(Weight = 0, ftRegular, ftBold);

  Total := MeasureLine(L^, Style, Size, Parts);
  Scale := 1;
  if Total > MaxW then
    Scale := MaxW / Total;
  Size := Size * Scale;
  Total := Total * Scale;
  case Align of
    taCenter:       X := X - Total / 2;
    taRightJustify: X := X - Total;
  end;
  for I := 0 to High(Parts) do
  begin
    Parts[I].X := X + Parts[I].X * Scale;
    Parts[I].W := Parts[I].W * Scale;
  end;

  // the party hides every second line: a bar for every word, so that the rhythm can be seen
  if Party.HidesLine(Index) then
  begin
    DrawBlanks;
    Exit;
  end;

  // soft shadow
  PrintAll(Black, 0, 4, Alpha * 0.3);
  PrintAll(Black, -2, 2, Alpha * 0.25);
  PrintAll(Black, 2, 2, Alpha * 0.25);

  Beat := LyricsState.MidBeat;
  if not Current or (Beat < L^.Notes[0].StartBeat) then
  begin
    PrintAll(White, 0, 0, Alpha);
    Exit;
  end;

  // the syllable being sung
  Cur := 0;
  while (Cur < High(Parts)) and (Beat >= Parts[Cur + 1].Start) do
    Inc(Cur);
  Progress := Limit01((Beat - Parts[Cur].Start) / Max(1, Parts[Cur].Duration));
  // the last line of the song fades away
  if (Index = High(CurrentSong.Tracks[Track].Lines)) and (Cur = High(Parts)) then
    Alpha := Alpha * Limit01(1 - (Beat - Parts[Cur].Start - Parts[Cur].Duration) / 15);

  Fill := Parts[Cur].X + Parts[Cur].W * Progress;
  Renderer.ClipText := true;
  if Fill > 2 then
  begin
    Renderer.SetTextClipBoundary(Fill, cdRight);
    PrintAll(fFocus, 0, 0, Alpha);
  end;
  if Fill < UIW - 2 then
  begin
    Renderer.SetTextClipBoundary(Fill, cdLeft);
    PrintAll(White, 0, 0, Alpha);
  end;
  Renderer.ClipText := false;
  ResetFont;
end;

procedure TSingHud.DrawLyrics;
var
  T, N, P: integer;
  Y, X, Beat, Wait, Start, A, Edge, Total: single;
  L: PLine;
  Parts: TLyricParts;

  // a pill runs to the first word and reaches it when it has to be sung
  procedure Pill(Target, MidY: single);
  begin
    if Length(L^.Notes) = 0 then
      Exit;
    Start := L^.Notes[0].StartBeat - L^.StartBeat; // pause before this line
    Wait := L^.Notes[0].StartBeat - Beat;
    if (Start <= 8) or (Wait <= 0) then
      Exit;
    Start := Min(Start, 40);
    if Wait >= Start then
      Exit;
    A := 1 - Wait / Start;
    Box(Target - 54 - 340 * (1 - A), MidY - 15, 54, 30, 15, fFocus, 0.35 + 0.65 * A);
  end;

begin
  Beat := LyricsState.MidBeat;

  if not Duo then
  begin
    N := CurrentSong.Tracks[0].CurrentLine;
    if N > High(CurrentSong.Tracks[0].Lines) then
      Exit;
    L := @CurrentSong.Tracks[0].Lines[N];
    // nothing moves or grows here, fast songs leave no time for that
    DrawLyricLine(0, N, UIW / 2, 878, UIW - 2 * UIEdge, 76, taCenter, 1, 1, true);
    DrawLyricLine(0, N + 1, UIW / 2, 966, UIW - 2 * UIEdge, 54, taCenter, 0, 0.85, false);

    Total := Min(MeasureLine(L^, ftBold, 76, Parts), UIW - 2 * UIEdge);
    Pill(UIW / 2 - Total / 2 - 26, 857);
    Exit;
  end;

  for T := 0 to 1 do
  begin
    Y := 858 + T * 88;
    N := CurrentSong.Tracks[T].CurrentLine;
    if N > High(CurrentSong.Tracks[T].Lines) then
      Continue;
    L := @CurrentSong.Tracks[T].Lines[N];
    Pill(UIEdge - 14, Y);
    X := UIEdge;
    for P := 0 to PlayersPlay - 1 do
      if (P mod 2 = T) then
      begin
        Portrait(FaceOf(P), FaceName(ScreenSing.PlayerNames[P + 1]), X, Y - 36, 72, ColorOf(P));
        X := X + 82;
      end;
    X := X + 16;
    // this part has nothing to sing for a while
    Edge := 1;
    if (Length(L^.Notes) > 0) and ((L^.Notes[0].StartBeat - Beat) * 60 / Max(1, CurrentSong.BPM) > 6) then
      Edge := 0.6;
    DrawLyricLine(T, N, X, Y + 58 * 0.343, UIW - UIEdge - X, 58, taLeftJustify, 1,
      Edge, true);
  end;
end;

// ---------------------------------------------------------------- time bar

procedure TSingHud.DrawTimeBar;
const
  TrackH = 10;
var
  Rows, T, I, P: integer;
  Left, Width, Y, Pos, X1, X2, Now: single;
  Own: array[0..1] of TRGB;
  Cols: array of TRGB;
  Both, C, Next: TRGB;
  NextAlpha: single;
  S: TShape;
  Text: UTF8String;
begin
  Left := UIEdge;
  Width := UIW - 2 * UIEdge - 114;
  Now := LyricsState.GetCurrentTime();
  Pos := Limit01((Now - fT0) / Max(1, fT1 - fT0));
  Rows := 1 + Ord(Duo);
  Y := 1021 - (Rows * TrackH + (Rows - 1) * 4) / 2;

  if Rows = 2 then
  begin
    for T := 0 to 1 do
    begin
      SetLength(Cols, 0);
      for P := 0 to PlayersPlay - 1 do
        if P mod 2 = T then
        begin
          SetLength(Cols, Length(Cols) + 1);
          Cols[High(Cols)] := ColorOf(P);
        end;
      Own[T] := MixOKLab(Cols);
    end;
    SetLength(Cols, PlayersPlay);
    for P := 0 to PlayersPlay - 1 do
      Cols[P] := ColorOf(P);
    Both := MixOKLab(Cols);
  end;

  for T := 0 to Rows - 1 do
  begin
    Box(Left, Y, Width, TrackH, TrackH / 2, White, 0.12);
    for I := 0 to High(fBlocks[T]) do
    begin
      X1 := Left + fBlocks[T][I].X1 * Width;
      X2 := Left + fBlocks[T][I].X2 * Width;
      C := fFocus;
      Next := White;
      NextAlpha := 0.5;
      if Rows = 2 then
      begin
        if fBlocks[T][I].Both then
          C := Both
        else
          C := Own[T];
        Next := C;
        NextAlpha := 0.62;
      end;
      S := Shape(X1, Y, Max(4, X2 - X1), TrackH, TrackH / 2, Next, NextAlpha);
      S.Clip := true;
      S.ClipY1 := 0;
      S.ClipY2 := UIH;
      S.ClipX1 := Left + Pos * Width;
      S.ClipX2 := UIW;
      if S.ClipX1 < X2 then
        Renderer.DrawShape(S);
      S.ColR := C.R;
      S.ColG := C.G;
      S.ColB := C.B;
      S.Alpha := 1;
      S.ClipX2 := S.ClipX1;
      S.ClipX1 := 0;
      if S.ClipX2 > X1 then
        Renderer.DrawShape(S);
    end;
    Y := Y + TrackH + 4;
  end;
  X1 := Rows * TrackH + (Rows - 1) * 4;
  Box(Left + Pos * Width - 3, 1021 - X1 / 2 - 7, 6, X1 + 14, 3, White);

  Text := UTF8Encode(WideString(WideChar($2212))) + Clock(fT1 - Max(Now, fT0));
  TextMid(Text, UIW - UIEdge, 1021, 28, wtLabel, White, 0.85, alRight);
end;

// ---------------------------------------------------------------- before singing starts

procedure TSingHud.DrawChip(X, Y: single; Alpha: single);
var
  MaxW: single;
begin
  MaxW := 900;
  if Assigned(fCover) then
    Picture(fCover, X, Y, 84, 84, 10, Alpha)
  else
    Portrait(nil, CurrentSong.Title, X, Y, 84, fSongCol, Alpha);
  TextMid(FitText(StringReplace(CurrentSong.Title, ' [DUET]', '', [rfIgnoreCase]), MaxW, 30, wtLabel), X + 106, Y + 24, 30, wtLabel, White, Alpha, alLeft, 0.8);
  TextMid(FitText(CurrentSong.Artist, MaxW, 30, wtLabel), X + 106, Y + 60, 30, wtLabel, White, Alpha, alLeft, 0.8);
end;

procedure TSingHud.DrawIntro;
var
  Now, Next, Left, Y, A, W, T: single;
  I, Number: integer;
  Medley, Rule: UTF8String;
begin
  Now := LyricsState.GetCurrentTime();
  Next := NextStart;
  Left := Next - Now;
  Y := IfThen(Duo, 666, 706);

  // which song this is, until somebody sings
  A := Limit01((fFirstNote - Now) / 0.4);
  if A > 0 then
  begin
    DrawChip(UIEdge, Y, A);
    if Party.Running then
    begin
      // what kind of round this is, once more
      Rule := KindRule(Party.Round, Party.OneMic);
      Number := 0;
      if TextW(Rule, 30) > 640 then // the countdown is in the middle
      begin
        Number := Pos('. ', Rule);
        // one long sentence: the first words that fit
        if Number = 0 then
          for I := 1 to Length(Rule) do
            if (Rule[I] = ' ') and (TextW(Copy(Rule, 1, I - 1), 30) <= 600) then
              Number := I - 1;
      end;
      T := Y;
      if Number > 0 then
        T := Y - 40;
      TextAt(KindName(Party.Round.Kind), UIW - UIEdge, T + 34, 52, wtBlack, White, A, alRight, 0.8);
      if Number > 0 then
        TextAt(Copy(Rule, Number + 2, 200), UIW - UIEdge, T + 116, 30, wtLabel, White, A, alRight, 0.8);
      TextAt(Copy(Rule, 1, IfThen(Number > 0, Number, 200)), UIW - UIEdge, T + 78, 30, wtLabel, White, A, alRight, 0.8);
    end;
    if Singing.Medley and not Party.Running then
    begin
      Medley := Format(Tr('HUD_MEDLEY'), [PlaylistMedley.CurrentMedleySong, PlaylistMedley.NumMedleySongs]);
      TextAt(Medley, UIEdge, Y - 20, 28, wtLabel, White, A, alLeft, 0.8);
    end;
  end;
  if Next < 0 then
  begin
    if Now > fFirstNote then
      ScreenSing.CountIn := false;
    Skipped := false;
    Exit;
  end;

  if not Singing.Medley and (Left > 6) then
  begin
    W := TextW(Tr('HUD_SKIP'), 34, wtLabel);
    T := UIW - UIEdge - W;
    TextMid(Tr('HUD_SKIP'), T, Y + 42, 34, wtLabel, White, Limit01((Left - 6) / 0.4), alLeft, 0.8);
    Cap('S', pbSouth, T - 66, Y + 42, Limit01((Left - 6) / 0.4));
  end;

  // 3, 2, 1
  if Skipped or ScreenSing.CountIn or (Singing.Medley and (Now < fFirstNote)) then
  begin
    Number := Ceil(Left);
    if (Number >= 1) and (Number <= 3) then
    begin
      T := 1 - Frac(Left); // since this number came
      if Frac(Left) = 0 then
        T := 0;
      TextMid(IntToStr(Number), UIW / 2, 718 + 14 * (1 - EaseOut(T * 5)), 150, wtBlack, White, Min(EaseOut(T * 5), Limit01((1 - T) * 5)), alCenter, 0.8);
    end;
  end;
end;

// The kind of round at the top, the common goal, and when the microphones are handed over.
procedure TSingHud.DrawParty;
const
  BAR_W = 420;
var
  Text: UTF8String;
  Face: TProfile;
  X, W, A, Left, Now: single;
  Sum: integer;

  // how far it is to a number of points, for both together or for each
  procedure Bars(const Title: UTF8String; const Points: array of integer; Goal: integer);
  var
    I: integer;
    Part: single;
    Col: TRGB;
  begin
    Box(UIW / 2 - BAR_W / 2 - 28, 40, BAR_W + 56, 108 + 22 * Length(Points), 24, Black, 0.6);
    TextMid(KindName(Party.Round.Kind), UIW / 2, 66, 28, wtLabel, White, 1, alCenter);
    TextMid(Title, UIW / 2, 106, 36, wtBold, White, 1, alCenter);
    for I := 0 to High(Points) do
    begin
      Box(UIW / 2 - BAR_W / 2, 138 + 22 * I, BAR_W, 14, 7, White, 0.2);
      Part := Limit01(Points[I] / Max(1, Goal));
      Col := White;
      if Length(Points) > 1 then
        Col := ColorOf(I);
      if (Part = 1) and (Length(Points) = 1) then
        Col := RGB(GOLDEN);
      if Part > 0 then
        Box(UIW / 2 - BAR_W / 2, 138 + 22 * I, Max(14, BAR_W * Part), 14, 7, Col);
    end;
  end;

  // above the lyrics
  procedure Banner(const Title: UTF8String; Face: TProfile; const Col: TRGB; Alpha: single);
  var
    Wide, X, Size: single;
  begin
    X := IfThen(Assigned(Face), 112, 0);
    Size := Min(60, 60 * (UIW - 2 * UIEdge - 96 - X) / Max(1, TextW(Title, 60, wtBlack)));
    Wide := TextW(Title, Size, wtBlack) + 96 + X;
    Box(UIW / 2 - Wide / 2, 656, Wide, 124, 30, Col, Alpha);
    if Assigned(Face) and (Alpha > 0.5) then
      Portrait(Face.Texture, FaceName(Face.Name), UIW / 2 - Wide / 2 + 16, 672, 92, Face.Col);
    TextMid(Title, UIW / 2 - Wide / 2 + 48 + X, 718, Size, wtBlack, Black, Alpha);
  end;

begin
  Now := LyricsState.GetCurrentTime();
  if Party.Round.Kind = rkRace then
    Party.Race(fShown[0], fShown[1])
  else if Party.Round.Kind = rkHold then
    Party.Hold(fShown[0], fShown[1]);

  // it is over, nothing to sing any more
  if Party.RaceWinner >= 0 then
  begin
    Box(-2, -2, UIW + 4, UIH + 4, 0, Black);
    Face := Party.FaceOf(Party.RaceWinner);
    Portrait(Face.Texture, FaceName(Face.Name), UIW / 2 - 170, 250, 340, ColorOf(Party.RaceWinner));
    if Party.Round.Kind = rkHold then
      Text := Format(Tr('UI_PT_HOLD_WON'), [ScreenSing.PlayerNames[Party.RaceWinner + 1]])
    else
      Text := Format(Tr('UI_PT_RACE_WON'), [ScreenSing.PlayerNames[Party.RaceWinner + 1]]);
    W := Min(120, 120 * (UIW - 2 * UIEdge) / Max(1, TextW(Text, 120, wtBlack)));
    TextMid(Text, UIW / 2, 720, W, wtBlack, White, 1, alCenter);
    Exit;
  end;

  Left := Party.TurboLeft(Now);
  if (Party.Round.Kind = rkTogether) and not Party.OneMic then
  begin
    Sum := fShown[0] + fShown[1];
    Bars(Format(Tr('UI_PT_SUM'), [Thousands(Sum), Thousands(Party.Round.Target)]), [Sum], Party.Round.Target);
  end
  else if Party.Round.Kind = rkTogether then
  begin
    Sum := fShown[0] + Party.Turn * Party.FirstPoints;
    Bars(Format(Tr('UI_PT_SUM'), [Thousands(Sum), Thousands(Party.Round.Target)]), [Sum], Party.Round.Target);
  end
  else if Party.Round.Kind = rkRace then
    Bars(Format(Tr('UI_PT_UP_TO'), [Thousands(Party.Round.Target)]), [fShown[0], fShown[1]], Party.Round.Target)
  else if Party.Round.Kind = rkClosest then
  begin
    // the number sits at four fifths of the bars: who goes past it sees it at once
    Bars(Format(Tr('UI_PT_AIM'), [Thousands(Party.Round.Target)]), [fShown[0], fShown[1]], Round(Party.Round.Target * 1.25));
    Box(UIW / 2 - BAR_W / 2 + BAR_W * 0.8 - 3, 130, 6, 52, 3, RGB(GOLDEN));
  end
  else if Party.Round.Kind = rkHold then
  begin
    // the form of both, the line moves to the right; nobody falls out in the middle of a line
    Bars(Tr('UI_PT_HOLD_NOW'), [Round(Party.HoldForm(0) * 1000), Round(Party.HoldForm(1) * 1000)], 1000);
    Box(UIW / 2 - BAR_W / 2 + BAR_W * Party.HoldLine(Now) - 3, 130, 6, 52, 3, RGB(GOLDEN));
  end
  else if (Party.Round.Twist = twBackup) and (Left = 0) then
  begin
    // how loud the record still sings along: a bar that empties with every good line
    Text := Tr('UI_PT_TW_ORIGINAL');
    W := Max(TextW(Text, 36, wtBold), 240) + 60;
    Box(UIW / 2 - W / 2, 52, W, 92, 22, Black, 0.6);
    TextMid(Text, UIW / 2, 82, 36, wtBold, White, 1, alCenter);
    fBackup := fBackup + (Party.BackupLevel - fBackup) * Limit01(fStep * 4);
    Box(UIW / 2 - W / 2 + 30, 114, W - 60, 14, 7, White, 0.2);
    if fBackup > 0.01 then
      Box(UIW / 2 - W / 2 + 30, 114, Max(14, (W - 60) * fBackup), 14, 7, White);
  end
  else if Party.InBlackout(Now) and (Left = 0) then
  begin
    Text := Tr('UI_PT_TW_BLACK');
    W := TextW(Text, 36, wtBold) + 60;
    Box(UIW / 2 - W / 2, 52, W, 68, 22, Black, 0.85);
    TextMid(Text, UIW / 2, 86, 36, wtBold, White, 1, alCenter);
  end
  else if (Party.Round.Kind <> rkDuel) and (Left = 0) then
  begin
    Text := FitText(KindName(Party.Round.Kind), 560, 36, wtBold);
    W := TextW(Text, 36, wtBold) + 60;
    Box(UIW / 2 - W / 2, 52, W, 68, 22, Black, 0.6);
    TextMid(Text, UIW / 2, 86, 36, wtBold, White, 1, alCenter);
  end;

  // double points: below the goal if there is one
  if Left > 0 then
  begin
    X := 52;
    if Party.Round.Kind = rkTogether then
      X := 186;
    Text := Format(Tr('UI_PT_TURBO_LEFT'), [Ceil(Left)]);
    W := TextW(Text, 36, wtBlack) + 60;
    Box(UIW / 2 - W / 2, X, W, 68, 22, RGB(GOLDEN));
    TextMid(Text, UIW / 2, X + 34, 36, wtBlack, Black, 1, alCenter);
  end;

  // hand over: the number counts down to the end of the line
  if Party.NextSwap > 0 then
  begin
    Left := Party.NextSwap - Now;
    if Left <= 5 then
    begin
      // whoever is next has to notice it, with a face if it is one
      Text := Party.NextName(0);
      Face := nil;
      if Party.Round.Kind = rkSwap then
        Text := Format(Tr('UI_PT_AND'), [Text, Party.NextName(1)])
      else
        Face := Party.NextFace;
      Banner(Format(Tr('UI_PT_HAND_OVER'), [Text, Max(1, Ceil(Left))]), Face, RGB(GOLDEN), EaseOut((5 - Left) * 4));
      Exit;
    end;
  end;
  if Party.SinceSwap(Now) < 2.5 then
  begin
    A := Min(EaseOut(Party.SinceSwap(Now) * 5), Limit01((2.5 - Party.SinceSwap(Now)) / 0.3));
    if PlayersPlay = 1 then
      Text := Format(Tr('UI_PT_NOW'), [ScreenSing.PlayerNames[1]])
    else
      Text := Format(Tr('UI_PT_YOUR_TURN'), [ScreenSing.PlayerNames[1], ScreenSing.PlayerNames[2]]);
    if PlayersPlay = 1 then
      Banner(Text, Party.FaceOf(0), White, A)
    else
      Banner(Text, nil, White, A);
  end
  else if Party.SinceTurbo(Now) < 2.5 then
    Banner(Tr('UI_PT_TURBO'), nil, RGB(GOLDEN), Min(EaseOut(Party.SinceTurbo(Now) * 5), Limit01((2.5 - Party.SinceTurbo(Now)) / 0.3)))
  else if Party.SinceTwist(Now) < 3.5 then
  begin
    case Party.Round.Twist of
      twDropOut:  Text := Tr('UI_PT_TW_DROP');
      twBlackout: Text := Tr('UI_PT_TW_BLACK_NOW');
      else        Text := Tr('UI_PT_TW_BACKUP');
    end;
    Banner(Text, nil, White, Min(EaseOut(Party.SinceTwist(Now) * 5), Limit01((3.5 - Party.SinceTwist(Now)) / 0.3)));
  end
  else if Party.SinceLight(Now) < 2 then
    Banner(Tr('UI_PT_TW_LIGHT'), nil, White, Min(EaseOut(Party.SinceLight(Now) * 5), Limit01((2 - Party.SinceLight(Now)) / 0.3)));
end;

// ---------------------------------------------------------------- pause

procedure TSingHud.DrawPause;
begin
  // the focus color has to be read on a bright video too
  FadeBox(0, 0.66 * UIH, 0.74, 0.8);
  FadeBox(0.66 * UIH, UIH, 0.8, 0.94);
  DrawChip(UIEdge, 84, 1);
  DrawMenu;
end;

function TSingHud.MenuItem(I: integer): integer;
var
  Item: integer;
begin
  for Item := 0 to 6 do
  begin
    if (Item = miRestart) and Singing.Medley then
      Continue;
    // a round in a party is sung to the end, or not at all
    if (Item = miFinish) and Party.Running then
      Continue;
    // only for songs with a track without vocals
    if (Item = miVocals) and not (Assigned(CurrentSong.Karaoke) and CurrentSong.Karaoke.IsSet) then
      Continue;
    // the round decides about the voice of the record
    if (Item = miVocals) and Party.OwnsVocals then
      Continue;
    if I = 0 then
      Exit(Item);
    Dec(I);
  end;
  Result := -1;
end;

function TSingHud.MenuCount: integer;
begin
  Result := 0;
  while MenuItem(Result) >= 0 do
    Inc(Result);
end;

function TSingHud.MenuText(Item: integer): UTF8String;
var
  Ms: integer;
begin
  case Item of
    miContinue: Result := Tr('HUD_CONTINUE');
    miRestart:  Result := Tr('HUD_RESTART');
    miTiming:
      begin
        Ms := ScreenSing.LyricsShift;
        if Ms = 0 then
          Result := Tr('HUD_TIMING')
        else if Ms < 0 then
          Result := Format(Tr('HUD_TIMING_EARLIER'), [-Ms])
        else
          Result := Format(Tr('HUD_TIMING_LATER'), [Ms]);
      end;
    miVocals:
      if AudioPlayback.GetVocalsBalance > 0.5 then
        Result := Tr('HUD_VOCALS_OFF')
      else
        Result := Tr('HUD_VOCALS_ON');
    miFinish:   Result := Tr('HUD_FINISH');
    miOther:    Result := Tr('HUD_OTHER');
  else
    Result := Tr('HUD_KEYS');
  end;
end;

procedure TSingHud.DrawMenu;
var
  I: integer;
  MidY, X: single;
  Hint: UTF8String;
begin
  for I := 0 to MenuCount - 1 do
  begin
    // follows the selection within about 0.2 s
    fGrow[I] := fGrow[I] + (Ord(I = fMenuSel) - fGrow[I]) * Limit01(fStep * 18);
    MidY := 253 + I * 100;
    if I = fMenuSel then
      TextMid(MenuText(MenuItem(I)), UIEdge, MidY, 60 * (1 + 0.3 * fGrow[I]), wtBlack, fFocus, 1, alLeft, 0.8)
    else
      TextMid(MenuText(MenuItem(I)), UIEdge, MidY, 60 * (1 + 0.3 * fGrow[I]), wtBold, White, 0.78, alLeft, 0.8);
  end;
  if MenuItem(fMenuSel) = miTiming then
    TextMid(Tr('HUD_TIMING_HELP'), UIEdge, 1030, 30, wtLabel, White, 1);

  X := UIW - UIEdge;
  Hint := Tr('HUD_CONTINUE');
  TextMid(Hint, X, 1030, 28, wtLabel, White, 1, alRight);
  X := X - TextW(Hint, 28) - 14 - CapW('Esc', pbEast);
  Cap('Esc', pbEast, X, 1030);
  X := X - 44;
  Hint := Tr('HUD_CHOOSE');
  TextMid(Hint, X, 1030, 28, wtLabel, White, 1, alRight);
  X := X - TextW(Hint, 28) - 14 - CapW(Tr('HUD_ENTER'), pbSouth);
  Cap(Tr('HUD_ENTER'), pbSouth, X, 1030);
end;

procedure TSingHud.ShowKeys(Resume: boolean);
begin
  fView := pvKeys;
  fResume := Resume;
end;

procedure TSingHud.CloseKeys;
begin
  fView := pvMenu;
  if fResume then
    ScreenSing.Pause;
end;

procedure TSingHud.MenuRun;
begin
  case MenuItem(fMenuSel) of
    miContinue: ScreenSing.Pause;
    miRestart:
      begin
        ScreenSing.Pause;
        ScreenSing.Restart;
      end;
    miTiming: ; // left and right change it
    miVocals: AudioPlayback.ToggleKaraoke;
    miFinish: ScreenSing.Leave;
    miOther:  ScreenSing.OtherSong;
    miKeys:   ShowKeys(false);
  end;
end;

function TSingHud.ParseKey(Key: cardinal): boolean;
var
  Count, Step: integer;
begin
  Result := true;
  Step := 0;
  case Key of
    SDLK_LEFT: Step := -1;
    SDLK_RIGHT: Step := 1;
  end;

  if fView = pvKeys then
  begin
    case Key of
      SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_RETURN, SDLK_KP_ENTER, SDLK_F1, SDLK_TAB: CloseKeys;
    end;
    Exit;
  end;

  Count := MenuCount;
  case Key of
    SDLK_UP: fMenuSel := (fMenuSel + Count - 1) mod Count;
    SDLK_DOWN: fMenuSel := (fMenuSel + 1) mod Count;
    SDLK_LEFT, SDLK_RIGHT:
      if MenuItem(fMenuSel) = miTiming then
        ScreenSing.ShiftLyrics(Step * 10);
    SDLK_RETURN, SDLK_KP_ENTER: MenuRun;
    SDLK_ESCAPE, SDLK_BACKSPACE: ScreenSing.Pause;
  else
    Result := false;
  end;
end;

function TSingHud.ParseMouse(X, Y: real; Click: boolean): boolean;
var
  I: integer;
begin
  Result := true;
  // from the old grid to square units
  X := X * UIW / RenderW;
  Y := Y * UIH / RenderH;
  if fView = pvKeys then
  begin
    if Click then
      CloseKeys;
    Exit;
  end;
  I := Floor((Y - 203) / 100);
  if (X >= UIEdge) and (X < UIEdge + 1100) and (I >= 0) and (I < MenuCount) then
  begin
    fMenuSel := I;
    if Click then
    begin
      if MenuItem(I) = miTiming then
      begin
        // left half earlier, right half later
        if X < UIEdge + 420 then
          ScreenSing.ShiftLyrics(-10)
        else
          ScreenSing.ShiftLyrics(10);
      end
      else
        MenuRun;
    end;
  end;
end;

end.
