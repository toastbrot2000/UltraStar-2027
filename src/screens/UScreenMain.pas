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

unit UScreenMain;

{*
 * Main menu over the video of one of the songs.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  USong,
  UUIScreen;

type
  TScreenMain = class(TUIScreen)
    private
      fSel: integer;
      fUpdating: boolean; // the player waits here for the update
      fGrow: array[0..5] of single;
      procedure Choose;
      procedure GoBy(Dir: integer);
      procedure Go(Target: PMenu; NeedsSongs: boolean = false);
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Clicked(ID: integer); override;
      procedure Hovered(ID: integer); override;
      procedure Wheel(Dir: integer); override;
      procedure Answered(Tag: integer); override;
      procedure Say(var S: TSpoken); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      constructor Create; override;
      procedure OnShow; override;
      procedure OnShowFinish; override;
      procedure OnHide; override;
      function Draw: boolean; override;
  end;

function RandomVideoSong: TSong; // nil if none was found

implementation

uses
  UAccessibility,
  UPopup,
  UVideo,
  SysUtils,
  USetups,
  sdl2,
  Math,
  UCanvas,
  UCommon,
  UCompanion,
  UPhone,
  UUpdate,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  UMusic,
  URenderer,
  USongs;

const
  Entries: array[0..5] of string = ('UI_SING', 'UI_PARTY', 'UI_PLAYERS', 'UI_STATS', 'UI_OPTIONS', 'UI_QUIT');

  ASK_UPDATE = 2;

var
  SlowGraphics: boolean;

constructor TScreenMain.Create;
begin
  inherited;
  Back := bdMenu;
  SlowGraphics := Renderer.SoftwareRendering;
end;

// a real music video; covers that were turned into a video stay below 660
function Moves(Song: TSong): boolean;
const
  ENOUGH = 700; // kbit per second with sound
begin
  Result := Assigned(Song.Video) and Song.Video.IsSet and
    not (Assigned(Song.Background) and Song.Background.IsSet) and
    (VideoDataRate(Song.Path.Append(Song.Video)) >= ENOUGH);
end;

function RandomVideoSong: TSong;
var
  I, Tries: integer;
begin
  Result := nil;
  if Length(CatSongs.Song) = 0 then
    Exit;
  for Tries := 1 to 60 do
  begin
    I := Random(Length(CatSongs.Song));
    if Moves(CatSongs.Song[I]) then
      Exit(CatSongs.Song[I]);
  end;
end;

// to the next entry, round the end
procedure TScreenMain.GoBy(Dir: integer);
begin
  fSel := (fSel + Length(Entries) + Dir) mod Length(Entries);
end;

procedure TScreenMain.OnShow;
var
  Song: TSong;
begin
  inherited;

  // another song every time
  Song := RandomVideoSong;
  if Assigned(Song) then
    Preview.Silent(Song)
  else
    Preview.Stop;
end;

function TScreenMain.BackSong: TSong;
begin
  Result := Preview.Song;
end;

// keeps the silent video that OnShow has chosen
function TScreenMain.WantsPreview: boolean;
begin
  Result := true;
end;

function TScreenMain.Draw: boolean;
begin
  Result := inherited Draw;
  if SlowGraphics and not Popup.Visible then
  begin
    SlowGraphics := false;
    Popup.Error(Language.Translate('ERROR_SOFTWARE_RENDERING'));
  end;
end;

// without songs the song selection explains what to do
procedure TScreenMain.Go(Target: PMenu; NeedsSongs: boolean);
begin
  if NeedsSongs and (Songs.SongList.Count = 0) then
    Target := @ScreenSongs;
  FadeTo(Target, SoundLib.Start);
end;

procedure TScreenMain.Choose;
begin
  case fSel of
    0: Go(@ScreenSongs);
    1: Go(@ScreenParty, true);
    2:
      begin
        ScreenPlayers.Open(true);
        Go(@ScreenPlayers);
      end;
    3: Go(@ScreenStatMain);
    4: Go(@ScreenSettings);
    5: Ask(Tr('UI_QUIT_ASK'), Tr('UI_QUIT_INFO'), Tr('UI_QUIT'), 1);
  end;
end;

procedure TScreenMain.OnShowFinish;
begin
  inherited;
  if Setups.IsNew and not Asking then
    Ask(Tr('UI_SYNC_NEW'), Format(Tr('UI_SYNC_NEW_INFO'), [Setups.Now.Sound]), Tr('UI_SYNC_GO'), ASK_SYNC);
end;

procedure TScreenMain.OnHide;
begin
  inherited;
  fUpdating := false;
end;

procedure TScreenMain.Answered(Tag: integer);
begin
  if Tag = ASK_UPDATE then
  begin
    fUpdating := true;
    Update.Load; // does nothing if it is there already
    Exit;
  end;
  if Tag = ASK_SYNC then
  begin
    ScreenSync.Open(@ScreenMain, true);
    FadeTo(@ScreenSync, SoundLib.Start);
    Exit;
  end;
  Display.Quit;
end;

procedure TScreenMain.Key(K: cardinal);
const
  Letters: array[0..5] of cardinal = (SDLK_S, SDLK_P, SDLK_L, SDLK_T, SDLK_O, SDLK_Q);
var
  I: integer;
begin
  for I := 0 to High(Letters) do
    if K = Letters[I] then
    begin
      fSel := I;
      Choose;
      Exit;
    end;
  case K of
    SDLK_UP, SDLK_LEFT: GoBy(-1);
    SDLK_DOWN, SDLK_RIGHT: GoBy(1);
    SDLK_HOME: fSel := 0;
    SDLK_END: fSel := High(Entries);
    SDLK_RETURN: Choose;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      begin
        fSel := High(Entries);
        Choose;
      end;
    SDLK_F1, SDLK_TAB:
      begin
        ScreenKeys.Open(@ScreenMain);
        FadeTo(@ScreenKeys, SoundLib.Start);
      end;
    SDLK_F5: RequestSongReload;
    SDLK_U:
      if Update.State in [usFound, usFailed, usReady] then
        Ask(Format(Tr('UI_UPDATE_ASK'), [Update.Release.Version]), Tr('UI_UPDATE_INFO'), Tr('UI_UPDATE_GO'), ASK_UPDATE);
    SDLK_H:
      if Phone.IsOn then
        Go(@ScreenUpNext);
    SDLK_F9:
      if Companion.IsOn then
      begin
        if not Companion.Live then
          Companion.OpenPage;
        Go(@ScreenUpNext);
      end;
  end;
end;

procedure TScreenMain.Clicked(ID: integer);
begin
  fSel := ID;
  Choose;
end;

procedure TScreenMain.Hovered(ID: integer);
begin
  fSel := ID;
end;

procedure TScreenMain.Wheel(Dir: integer);
begin
  if ((Dir < 0) and (fSel > 0)) or ((Dir > 0) and (fSel < High(Entries))) then
    GoBy(Sign(Dir));
end;

procedure TScreenMain.Say(var S: TSpoken);
begin
  S.Place := Tr('UI_MAIN_MENU');
  S.Focus := AccNth(Tr(Entries[fSel]), fSel + 1, Length(Entries));
  S.More := Update.Line;
end;

procedure TScreenMain.Paint;
var
  I: integer;
  MidY, Size, A: single;
  Weight: TWeight;
  S: UTF8String;
begin
  for I := 0 to High(Entries) do
  begin
    fGrow[I] := fGrow[I] + (Ord(I = fSel) - fGrow[I]) * Limit01(Step * 18);
    MidY := 190 + I * 110;
    Size := 60 * (1 + 0.3 * fGrow[I]);
    A := 0.78 + 0.22 * fGrow[I];
    Weight := wtBold;
    if I = fSel then
      Weight := wtBlack;
    S := Tr(Entries[I]);
    TextMid(S, UIEdge, MidY, Size, Weight, MixRGB(White, FocusColor, fGrow[I]), A);
    Zone(UIEdge - 20, MidY - 50, TextW(S, Size, Weight) + 40, 100, I);
  end;
  if Update.Line <> '' then
    TextMid(FitText(Update.Line, 700, 28, wtLabel), UIEdge, 990, 28, wtLabel, White);
  if fUpdating and (Update.State = usReady) then
  begin
    fUpdating := false;
    Display.Quit;
  end;
  Hint(Tr('HUD_ENTER'), Tr('HUD_CHOOSE'), SDLK_RETURN);
  if Update.State in [usFound, usFailed, usReady] then
    Hint('U', Tr('UI_UPDATE_GO'), SDLK_U);
  if Companion.IsOn then
    Hint('F9', Tr('UI_NEXT_SCREEN'), SDLK_F9);
  if Phone.IsOn then
    Hint('H', Tr('UI_PHONE_MENU'), SDLK_H);
  Hint('Esc', Tr('UI_QUIT'), SDLK_ESCAPE);
  DrawHints;
end;

end.
