// Changed in December 2026 for an unofficial fork of UltraStar Deluxe, see docs/CHANGES.md
{* UltraStar Deluxe - Karaoke Game
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *}

{
  Statistics of all songs: best scores, best singers, most sung songs
  and most sung artists.
}
unit UScreenStatMain;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UDataBase,
  UMenu,
  UProfiles,
  UJoystick,
  UUIScreen;

type
  TStatRow = record
    Profile: TProfile;
    Name, Second, Date: UTF8String;
    Value: integer;
    Level: integer; // -1 = none
  end;

  TScreenStatMain = class(TUIScreen)
    private
      fTab: TStatType;
      fReversed: boolean;
      fFirst, fTotal: integer;
      fOld: integer; // where the list was before the last scrolling, -1 = it is new
      fRows: array of TStatRow; // the visible ones
      fSummary: UTF8String;
      procedure Load;
      procedure Scroll(N: integer);
      procedure Choose(Tab: integer);
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Clicked(ID: integer); override;
      procedure Wheel(Dir: integer); override;
      procedure Say(var S: TSpoken); override;
    public
      constructor Create; override;
      procedure OnShow; override;
  end;

implementation

uses
  UAccessibility,
  sdl2,
  Classes,
  Math,
  SysUtils,
  UCanvas,
  UCommon,
  UGraphic,
  UMusic,
  USongs;

const
  ROWS = 8;
  ROW_H = 92;
  Tabs: array[TStatType] of string = ('UI_STAT_SCORES', 'UI_STAT_SINGERS', 'UI_STAT_SONGS', 'UI_STAT_ARTISTS');

constructor TScreenStatMain.Create;
begin
  inherited;
  Back := bdRead;
end;

procedure TScreenStatMain.OnShow;
begin
  inherited;
  fSummary := Format(Tr('UI_STAT_SUMMARY'), [Songs.SongList.Count,
    integer(DataBase.GetTotalEntrys(stBestScores)), integer(DataBase.GetTotalEntrys(stBestSingers))]);
  fFirst := 0;
  fOld := -1;
  Load;
end;

procedure TScreenStatMain.Load;
var
  List: TList;
  I: integer;
begin
  fTotal := DataBase.GetTotalEntrys(fTab);
  SetLength(fRows, 0);
  List := DataBase.GetStats(fTab, ROWS, fFirst, fReversed);
  if List = nil then
    Exit;
  SetLength(fRows, List.Count);
  for I := 0 to List.Count - 1 do
  begin
    fRows[I].Profile := nil;
    fRows[I].Level := -1;
    case fTab of
      stBestScores:
        with TStatResultBestScores(List[I]) do
        begin
          fRows[I].Name := Singer;
          fRows[I].Second := SongArtist + ', ' + SongTitle;
          fRows[I].Value := Score;
          fRows[I].Level := Min(Difficulty, 2);
          fRows[I].Date := DateText(Date);
        end;
      stBestSingers:
        with TStatResultBestSingers(List[I]) do
        begin
          fRows[I].Name := Player;
          fRows[I].Value := AverageScore;
        end;
      stMostSungSong:
        with TStatResultMostSungSong(List[I]) do
        begin
          fRows[I].Name := Title;
          fRows[I].Second := Artist;
          fRows[I].Value := TimesSung;
        end;
      stMostPopBand:
        with TStatResultMostPopBand(List[I]) do
        begin
          fRows[I].Name := ArtistName;
          fRows[I].Value := TimesSungTot;
        end;
    end;
    if fTab in [stBestScores, stBestSingers] then
    begin
      fRows[I].Profile := Profiles.Find(fRows[I].Name);
      if Assigned(fRows[I].Profile) then
        fRows[I].Name := fRows[I].Profile.Name;
    end;
  end;
  DataBase.FreeStats(List);
end;

procedure TScreenStatMain.Scroll(N: integer);
var
  New: integer;
begin
  New := Max(0, Min(fFirst + N, fTotal - ROWS));
  if New = fFirst then
    Exit;
  fOld := fFirst;
  fFirst := New;
  Load;
end;

procedure TScreenStatMain.Choose(Tab: integer);
begin
  fTab := TStatType((Tab + Length(Tabs)) mod Length(Tabs));
  fFirst := 0;
  fOld := -1;
  fReversed := false;
  AudioPlayback.PlaySound(SoundLib.Option);
  Load;
end;

procedure TScreenStatMain.Key(K: cardinal);
begin
  case K of
    SDLK_LEFT: Choose(Ord(fTab) - 1);
    SDLK_RIGHT: Choose(Ord(fTab) + 1);
    SDLK_TAB:
      if ShiftHeld then
        Choose(Ord(fTab) - 1)
      else
        Choose(Ord(fTab) + 1);
    SDLK_UP: Scroll(-1);
    SDLK_DOWN: Scroll(1);
    SDLK_PAGEUP: Scroll(-ROWS);
    SDLK_PAGEDOWN: Scroll(ROWS);
    SDLK_HOME: Scroll(-fTotal);
    SDLK_END: Scroll(fTotal);
    SDLK_R:
      begin
        fReversed := not fReversed;
        fFirst := 0;
        fOld := -1;
        Load;
      end;
    SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_RETURN: FadeTo(@ScreenMain, SoundLib.Back);
    SDLK_F1:
      begin
        ScreenKeys.Open(@ScreenStatMain);
        FadeTo(@ScreenKeys);
      end;
  end;
end;

procedure TScreenStatMain.Clicked(ID: integer);
begin
  Choose(ID);
end;

procedure TScreenStatMain.Wheel(Dir: integer);
begin
  Scroll(Dir);
end;

procedure TScreenStatMain.Say(var S: TSpoken);
var
  First, Last, I: integer;

  function Row(I: integer): UTF8String;
  begin
    if fReversed then
      Result := IntToStr(fTotal - fFirst - I)
    else
      Result := IntToStr(fFirst + I + 1);
    AccAppend(Result, fRows[I].Name, ', ');
    AccAppend(Result, fRows[I].Second, ', ');
    case fTab of
      stBestScores:
        begin
          AccAppend(Result, Format(Tr('ACC_POINTS'), [fRows[I].Value]), ', ');
          if fRows[I].Level >= 0 then
            AccAppend(Result, Tr(LevelNames[fRows[I].Level]), ', ');
          AccAppend(Result, fRows[I].Date, ', ');
        end;
      stBestSingers:
        AccAppend(Result, Format(Tr('UI_STAT_AVERAGE'), [Format(Tr('ACC_POINTS'), [fRows[I].Value])]), ', ');
      else
        if fRows[I].Value = 1 then
          AccAppend(Result, Tr('UI_STAT_ONCE'), ', ')
        else
          AccAppend(Result, Format(Tr('UI_STAT_TIMES'), [fRows[I].Value]), ', ');
    end;
  end;

begin
  S.Place := Tr('UI_STATS');
  S.Part := AccNth(Tr(Tabs[fTab]), Ord(fTab) + 1, Length(Tabs));
  if fReversed then
    AccAppend(S.Part, Tr('UI_STAT_REVERSE'), ', ');
  if Length(fRows) = 0 then
    S.Focus := Tr('UI_EMPTY');
  AccFresh(fOld, fFirst, ROWS, fTotal, First, Last);
  for I := 0 to High(fRows) do
    if (fFirst + I >= First) and (fFirst + I <= Last) then
      AccAppend(S.Focus, Row(I));
  // the rows that were read before
  if (fOld >= 0) then
    for I := 0 to High(fRows) do
      AccAppend(S.More, Row(I));
  AccAppend(S.More, fSummary);
end;

procedure TScreenStatMain.Paint;
var
  T: TStatType;
  I: integer;
  X, Y, W, TextX, TabW, MidY, Size: single;
  S: UTF8String;
  Weight: TWeight;
begin
  // the four lists, smaller on a narrow screen
  Size := 33;
  repeat
    Size := Size - 1;
    W := CapW('Tab', pbR2);
    for T := Low(Tabs) to High(Tabs) do
      W := W + 44 + TextW(Tr(Tabs[T]), Size, wtBold);
  until (W <= UIW - 2 * UIEdge) or (Size <= 24);
  X := UIEdge;
  for T := Low(Tabs) to High(Tabs) do
  begin
    Weight := wtLabel;
    if T = fTab then
      Weight := wtBold;
    S := Tr(Tabs[T]);
    TabW := TextW(S, Size, Weight);
    TextMid(S, X, 80, Size, Weight, White, IfThen(T = fTab, 1, 0.8));
    if T = fTab then
      Box(X, 106, TabW, 6, 3, FocusColor);
    Zone(X - 14, 44, TabW + 28, 76, Ord(T));
    X := X + TabW + 44;
  end;
  Cap('Tab', pbR2, X, 80);
  TextMid(fSummary, UIEdge, 168, 30, wtLabel, White, 0.85);

  X := UIEdge + 26;
  W := UIW - 2 * UIEdge - 52;
  for I := 0 to High(fRows) do
  begin
    Y := 214 + I * ROW_H;
    MidY := Y + ROW_H / 2;
    if not fReversed then
      TextMid(IntToStr(fFirst + I + 1), X, MidY, 36, wtBold, White)
    else
      TextMid(IntToStr(fTotal - fFirst - I), X, MidY, 36, wtBold, White);
    TextX := X + 96;
    if fTab in [stBestScores, stBestSingers] then
    begin
      if Assigned(fRows[I].Profile) then
        Portrait(fRows[I].Profile.Texture, FaceName(fRows[I].Name), TextX, Y + 12, 68, fRows[I].Profile.Col)
      else
        Portrait(nil, FaceName(fRows[I].Name), TextX, Y + 12, 68, RGB($474747));
      TextX := TextX + 92;
    end;
    if fRows[I].Second = '' then
      TextMid(FitText(fRows[I].Name, W - (TextX - X) - 360, 36, wtBold), TextX, MidY, 36, wtBold, White)
    else
    begin
      TextMid(FitText(fRows[I].Name, W - (TextX - X) - 560, 34, wtBold), TextX, MidY - 19, 34, wtBold, White);
      TextMid(FitText(fRows[I].Second, W - (TextX - X) - 560, 28, wtLabel), TextX, MidY + 20, 28, wtLabel, White, 0.85);
    end;
    case fTab of
      stBestScores:
        begin
          TextMid(Thousands(fRows[I].Value), X + W - 290, MidY, 40, wtBold, White, 1, alRight);
          LevelBars(X + W - 250, MidY + 11, fRows[I].Level, White);
          TextMid(fRows[I].Date, X + W, MidY, 28, wtLabel, White, 1, alRight);
        end;
      stBestSingers:
        TextMid(Format(Tr('UI_STAT_AVERAGE'), [Thousands(fRows[I].Value)]), X + W, MidY, 34, wtBold, White, 1, alRight);
      else
        if fRows[I].Value = 1 then
          TextMid(Tr('UI_STAT_ONCE'), X + W, MidY, 34, wtBold, White, 1, alRight)
        else
          TextMid(Format(Tr('UI_STAT_TIMES'), [fRows[I].Value]), X + W, MidY, 34, wtBold, White, 1, alRight);
    end;
  end;
  if Length(fRows) = 0 then
    TextMid(Tr('UI_EMPTY'), UIEdge, 260, 40, wtLabel, White)
  else if fTotal > ROWS then
  begin
    TextMid(Format(Tr('UI_FROM_TO'), [fFirst + 1, fFirst + Length(fRows), fTotal]), UIEdge, 1030, 28, wtLabel, White);
    Hint(ArrowsUp, Tr('UI_SCROLL'), SDLK_DOWN);
  end;
  if fReversed then
    Hint('R', Tr('UI_STAT_BEST_FIRST'), SDLK_R)
  else
    Hint('R', Tr('UI_STAT_REVERSE'), SDLK_R);
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
  DrawHints;
end;

end.
