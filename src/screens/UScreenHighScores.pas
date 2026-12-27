// Changed in December 2026 for an unofficial fork of UltraStar Deluxe, see docs/CHANGES.md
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

unit UScreenHighScores;

{*
 * All scores of a song in one list, whatever the difficulty was.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  UProfiles,
  USong,
  UUIScreen;

type
  TScreenHighScores = class(TUIScreen)
    private
      fFrom: PMenu;
      fSong: TSong;
      fScores: TSongScores;
      fFirst: integer;
      fOld: integer; // where the list was before the last scrolling, -1 = it is new
      procedure Scroll(N: integer);
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Say(var S: TSpoken); override;
      procedure Wheel(Dir: integer); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      constructor Create; override;
      procedure Open(Song: TSong; From: PMenu); // call before FadeTo
      procedure OnShow; override;
  end;

implementation

uses
  UAccessibility,
  sdl2,
  Math,
  SysUtils,
  UCanvas,
  UIni,
  UMusic;

const
  ROWS = 9;

constructor TScreenHighScores.Create;
begin
  inherited;
  Back := bdRead;
end;

procedure TScreenHighScores.Open(Song: TSong; From: PMenu);
begin
  fSong := Song;
  fFrom := From;
end;

procedure TScreenHighScores.OnShow;
begin
  inherited;
  fFirst := 0;
  fOld := -1;
  fScores := Profiles.ScoresOf(fSong, true);
end;

function TScreenHighScores.BackSong: TSong;
begin
  Result := fSong;
end;

function TScreenHighScores.WantsPreview: boolean;
begin
  Result := true;
end;

procedure TScreenHighScores.Scroll(N: integer);
var
  New: integer;
begin
  New := Max(0, Min(fFirst + N, Length(fScores) - ROWS));
  if New = fFirst then
    Exit;
  fOld := fFirst;
  fFirst := New;
end;

procedure TScreenHighScores.Key(K: cardinal);
begin
  case K of
    SDLK_UP: Scroll(-1);
    SDLK_DOWN: Scroll(1);
    SDLK_PAGEUP: Scroll(-ROWS);
    SDLK_PAGEDOWN: Scroll(ROWS);
    SDLK_HOME: Scroll(-MaxInt div 2);
    SDLK_END: Scroll(MaxInt div 2);
    SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_RETURN, SDLK_H: FadeTo(fFrom, SoundLib.Back);
  end;
end;

procedure TScreenHighScores.Wheel(Dir: integer);
begin
  Scroll(Dir);
end;

procedure TScreenHighScores.Say(var S: TSpoken);
var
  I, First, Last: integer;

  function Row(I: integer): UTF8String;
  var
    Rank: integer;
  begin
    Rank := I;
    while (Rank > 0) and (fScores[Rank - 1].Score = fScores[I].Score) do
      Dec(Rank);
    Result := IntToStr(Rank + 1) + ', ' + fScores[I].Name;
    AccAppend(Result, Format(Tr('ACC_POINTS'), [fScores[I].Score]), ', ');
    AccAppend(Result, Tr(LevelNames[fScores[I].Level]), ', ');
    AccAppend(Result, DateText(fScores[I].Date), ', ');
  end;

begin
  S.Part := AccBy(TitleOf(fSong), fSong.Artist);
  if Length(fScores) = 0 then
    S.Focus := Tr('UI_NOBODY');
  AccFresh(fOld, fFirst, ROWS, Length(fScores), First, Last);
  for I := First to Last do
    AccAppend(S.Focus, Row(I));
  if fOld >= 0 then
    for I := fFirst to Min(High(fScores), fFirst + ROWS - 1) do
      AccAppend(S.More, Row(I));
end;

procedure TScreenHighScores.Paint;
var
  I, K, Rank: integer;
  X, Y, W: single;
  S: TSongScore;
  New: boolean;
begin
  Headline(Tr('UI_HIGH_SCORES'));
  SongAtRight(fSong);
  X := UIEdge + 26;
  W := UIW - 2 * UIEdge - 52;
  for I := fFirst to Min(High(fScores), fFirst + ROWS - 1) do
  begin
    S := fScores[I];
    Y := 214 + (I - fFirst) * 86;
    New := false;
    for K := 0 to High(RoundRows) do
      New := New or ((RoundRows[K] <> 0) and (RoundRows[K] = S.Row));
    if New then
      Box(UIEdge, Y, UIW - 2 * UIEdge, 82, 20, White, 0.15);
    // equal points, equal place
    Rank := I;
    while (Rank > 0) and (fScores[Rank - 1].Score = S.Score) do
      Dec(Rank);
    TextMid(IntToStr(Rank + 1), X, Y + 41, 36, wtBold, White);
    if Assigned(S.Profile) then
      Portrait(S.Profile.Texture, FaceName(S.Profile.Name), X + 84, Y + 9, 64, S.Profile.Col)
    else
      Portrait(nil, FaceName(S.Name), X + 84, Y + 9, 64, RGB($474747));
    TextMid(FitText(S.Name, W - 84 - 92 - 880, 36, wtBold), X + 176, Y + 41, 36, wtBold, White);
    TextMid(Thousands(S.Score), X + W - 540, Y + 41, 40, wtBold, White, 1, alRight);
    LevelBars(X + W - 500, Y + 52, S.Level, White);
    TextMid(Tr(LevelNames[S.Level]), X + W - 450, Y + 41, 30, wtLabel, White);
    TextMid(DateText(S.Date), X + W, Y + 41, 30, wtLabel, White, 1, alRight);
  end;
  if Length(fScores) = 0 then
    TextMid(Tr('UI_NOBODY'), UIEdge, 260, 40, wtLabel, White)
  else if Length(fScores) > ROWS then
    TextMid(Format(Tr('UI_FROM_TO'), [fFirst + 1, Min(fFirst + ROWS, Length(fScores)), Length(fScores)]), UIEdge, 1030, 28, wtLabel, White);
  if Length(fScores) > ROWS then
    Hint(ArrowsUp, Tr('UI_SCROLL'), SDLK_DOWN);
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
  DrawHints;
end;

end.
