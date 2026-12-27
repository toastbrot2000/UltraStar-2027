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

unit UScreenPlayers;

{*
 * Who sings? One row of portraits before every song, one page with everybody
 * from the main menu.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UIni,
  UMenu,
  UProfiles,
  URecord,
  USong,
  UUIScreen;

type
  TScreenPlayers = class(TUIScreen)
    private
      fManage: boolean;
      fMics: integer;                // microphones that are set up
      fMicState: TBooleanDynArray;
      fMicHeard: array[0..IMaxPlayerCount-1] of cardinal;
      fLevel: array[0..IMaxPlayerCount-1] of single;
      fPicks: array[0..IMaxPlayerCount-1] of TProfile; // nil = guest
      fCount: integer;
      fReady: boolean;
      fPreset: boolean;              // the singers of the last song, Esc leaves at once
      fSwap: boolean;                // duet parts
      fSel: integer;
      fScroll: single;
      fGrow: array of single;
      fEditing: boolean;
      function ItemCount: integer;
      function ItemProfile(I: integer): TProfile;
      function IsGuest(I: integer): boolean;
      function IsNew(I: integer): boolean;
      function Picked(P: TProfile): integer;
      function CanStop: boolean;
      function Duet: boolean;
      function PartName(Mic: integer): UTF8String;
      procedure CheckMics;
      procedure Move(Step_: integer);
      procedure Choose;
      procedure Start;
      procedure Change;
      procedure EditSelected;
      procedure Leave;
      procedure DrawPerson(I: integer; X, Y, Size: single);
      procedure DrawRow;
      procedure DrawPages;
      procedure DrawMics;
      procedure DrawMic(Mic: integer; X, Y, W, H: single);
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Clicked(ID: integer); override;
      procedure Hovered(ID: integer); override;
      procedure Wheel(Dir: integer); override;
      procedure Say(var S: TSpoken); override;
      function BackSong: TSong; override;
      function WantsPreview: boolean; override;
    public
      From: PMenu; // where Esc leads
      constructor Create; override;
      procedure Open(Manage: boolean); // call before FadeTo
      procedure Edited(P: TProfile);   // the editor closed, nil = removed or cancelled
      procedure OnShow; override;
  end;

// microphones that are set up, counted up to the last one
function MicCount: integer;

implementation

uses
  UAccessibility,
  sdl2,
  Math,
  SysUtils,
  DateUtils,
  UCanvas,
  UDisplay,
  UGraphic,
  ULanguage,
  UMusic,
  UNote,
  USinging,
  USongs;

const
  STEP_X = 312;

function MicCount: integer;
var
  State: TBooleanDynArray;
  I: integer;
begin
  State := nil;
  Result := 0;
  AudioInputProcessor.CheckPlayersConfig(IMaxPlayerCount, State);
  for I := 0 to High(State) do
    if State[I] or (TestSinging and (I < Max(2, IPlayersVals[Ini.Players]))) then
      Result := I + 1;
  Result := Min(Result, 6); // as many as fit on the screen
end;

constructor TScreenPlayers.Create;
begin
  inherited;
  Back := bdRead;
end;

function TScreenPlayers.BackSong: TSong;
begin
  Result := Preview.Song;
  if not fManage and (CatSongs.Selected >= 0) and (CatSongs.Selected <= High(CatSongs.Song)) then
    Result := CatSongs.Song[CatSongs.Selected];
end;

function TScreenPlayers.WantsPreview: boolean;
begin
  Result := not fManage;
end;

procedure TScreenPlayers.Open(Manage: boolean);
begin
  fManage := Manage;
  fEditing := false;
  fCount := 0;
  fReady := false;
  fSwap := false;
end;

procedure TScreenPlayers.CheckMics;
var
  I: integer;
begin
  AudioInputProcessor.CheckPlayersConfig(IMaxPlayerCount, fMicState);
  fMics := 0;
  for I := 0 to High(fMicState) do
  begin
    if TestSinging and (I < Max(2, IPlayersVals[Ini.Players])) then
      fMicState[I] := true;
    if fMicState[I] then
      fMics := I + 1;
  end;
end;

procedure TScreenPlayers.OnShow;
var
  I, Old: integer;
begin
  inherited;
  if NewInputDevices then
    RefreshAudioInputDevices(aimFast);
  CheckMics;
  if fManage then
  begin
    fSel := Min(fSel, ItemCount - 1);
    Exit;
  end;

  // every microphone is open, so it can be tried out
  Old := PlayersPlay;
  PlayersPlay := IMaxPlayerCount;
  AudioInput.CaptureStart;
  PlayersPlay := Old;
  for I := 0 to High(fMicHeard) do
    fMicHeard[I] := SDL_GetTicks;

  if fEditing then
  begin
    fEditing := false;
    Exit;
  end;

  // the singers of the last song
  fCount := Min(SingerCount, Max(1, fMics));
  if fCount = 5 then
    fCount := 4;
  fPreset := false;
  for I := 0 to fCount - 1 do
  begin
    fPicks[I] := Singers[I];
    fPreset := fPreset or Assigned(Singers[I]);
  end;
  fPreset := fPreset or (Ini.LastSingers <> '');
  fReady := fPreset;
  if not fReady then
    fCount := 0;
  fSel := 0;
  fScroll := 0;
end;

// the profiles, then guest and new player
function TScreenPlayers.ItemCount: integer;
begin
  Result := Profiles.Count + 1 + Ord(not fManage);
end;

function TScreenPlayers.ItemProfile(I: integer): TProfile;
begin
  Result := nil;
  if (I >= 0) and (I < Profiles.Count) then
    Result := Profiles[I];
end;

function TScreenPlayers.IsGuest(I: integer): boolean;
begin
  Result := not fManage and (I = Profiles.Count);
end;

function TScreenPlayers.IsNew(I: integer): boolean;
begin
  Result := I = ItemCount - 1;
end;

function TScreenPlayers.Picked(P: TProfile): integer;
begin
  if Assigned(P) then
    for Result := 0 to fCount - 1 do
      if fPicks[Result] = P then
        Exit;
  Result := -1;
end;

// one to four or six can sing together
function TScreenPlayers.CanStop: boolean;
begin
  Result := (fCount > 0) and (fCount <> 5);
end;

function TScreenPlayers.Duet: boolean;
begin
  Result := not Singing.Medley and Assigned(BackSong) and BackSong.isDuet;
end;

function TScreenPlayers.PartName(Mic: integer): UTF8String;
var
  Part: integer;
begin
  Part := (Mic mod 2) xor Ord(fSwap);
  Result := '';
  if Part <= High(BackSong.DuetNames) then
    Result := Trim(BackSong.DuetNames[Part]);
  if (Result = '') or (Length(Result) <= 2) then
    Result := Format(Tr('UI_PART'), [Part + 1]);
end;

procedure TScreenPlayers.Move(Step_: integer);
var
  N, Tries: integer;
begin
  N := fSel;
  for Tries := 1 to ItemCount do
  begin
    N := (N + Step_ + ItemCount) mod ItemCount;
    if Picked(ItemProfile(N)) < 0 then
    begin
      fSel := N;
      Exit;
    end;
  end;
end;

procedure TScreenPlayers.Choose;
var
  P: TProfile;
begin
  P := ItemProfile(fSel);
  if IsNew(fSel) then
  begin
    EditSelected;
    Exit;
  end;
  if Picked(P) >= 0 then
    Exit;
  fPicks[fCount] := P;
  Inc(fCount);
  AudioPlayback.PlaySound(SoundLib.Option);
  if fCount >= fMics then
  begin
    fReady := CanStop;
    if not fReady then
    begin
      // there is no layout for five
      fPicks[fCount] := nil;
      Inc(fCount);
      fReady := true;
    end;
  end
  else
  begin
    fSel := 0;
    if Picked(ItemProfile(fSel)) >= 0 then
      Move(1);
  end;
end;

procedure TScreenPlayers.Start;
var
  I: integer;
begin
  if fMics = 0 then
  begin
    fCount := 1;
    fPicks[0] := nil;
  end;
  for I := 0 to High(Singers) do
    Singers[I] := nil;
  for I := 0 to fCount - 1 do
    Singers[I] := fPicks[I];
  SingerCount := fCount;
  ApplySingers;
  if fMics > 0 then
    SaveSingers;
  Profiles.SungNow;
  Singing.SwapParts := Duet and fSwap;
  FadeTo(@ScreenSing, SoundLib.Start);
end;

procedure TScreenPlayers.Change;
var
  I: integer;
begin
  fSel := 0;
  // start with the one who had mic 1
  for I := 0 to Profiles.Count - 1 do
    if (fCount > 0) and (Profiles[I] = fPicks[0]) then
      fSel := I;
  fCount := 0;
  fReady := false;
  fPreset := false;
end;

procedure TScreenPlayers.EditSelected;
begin
  if IsGuest(fSel) then
    Exit;
  AudioInput.CaptureStop;
  fEditing := true;
  ScreenProfileEdit.Open(ItemProfile(fSel), fManage);
  FadeTo(@ScreenProfileEdit, SoundLib.Start);
end;

procedure TScreenPlayers.Edited(P: TProfile);
var
  I, K: integer;
begin
  // picked players that do not exist any more
  for I := fCount - 1 downto 0 do
    if Assigned(fPicks[I]) and (Profiles.List.IndexOf(fPicks[I]) < 0) then
    begin
      for K := I to fCount - 2 do
        fPicks[K] := fPicks[K + 1];
      Dec(fCount);
    end;
  fSel := Min(fSel, ItemCount - 1);
  for I := 0 to Profiles.Count - 1 do
    if Profiles[I] = P then
      fSel := I;
  if Picked(ItemProfile(fSel)) >= 0 then
    Move(1);
end;

procedure TScreenPlayers.Leave;
begin
  AudioInput.CaptureStop;
  if fManage then
    FadeTo(@ScreenMain, SoundLib.Back)
  else
    FadeTo(From, SoundLib.Back);
end;

procedure TScreenPlayers.Key(K: cardinal);
begin
  if K = SDLK_F1 then
  begin
    AudioInput.CaptureStop;
    fEditing := true; // the choice stays
    ScreenKeys.Open(@ScreenPlayers);
    FadeTo(@ScreenKeys, SoundLib.Start);
    Exit;
  end;

  if fManage then
  begin
    case K of
      SDLK_LEFT: if fSel > 0 then Dec(fSel);
      SDLK_RIGHT: if fSel < ItemCount - 1 then Inc(fSel);
      SDLK_UP: if fSel >= 6 then Dec(fSel, 6);
      SDLK_DOWN:
        if fSel + 6 < ItemCount then
          Inc(fSel, 6)
        else if fSel div 6 < (ItemCount - 1) div 6 then
          fSel := ItemCount - 1;
      SDLK_HOME: fSel := 0;
      SDLK_END: fSel := ItemCount - 1;
      SDLK_RETURN, SDLK_E: EditSelected;
      SDLK_ESCAPE, SDLK_BACKSPACE: Leave;
    end;
    Exit;
  end;

  if fMics = 0 then
  begin
    case K of
      SDLK_RETURN: Start;
      SDLK_S:
        if Length(AudioInputProcessor.DeviceList) > 0 then
          FadeTo(@ScreenSettings, SoundLib.Start);
      SDLK_ESCAPE, SDLK_BACKSPACE: Leave;
    end;
    Exit;
  end;

  if fReady then
  begin
    case K of
      SDLK_RETURN: Start;
      SDLK_C, SDLK_LEFT, SDLK_RIGHT: Change;
      SDLK_D: if Duet then fSwap := not fSwap;
      SDLK_ESCAPE, SDLK_BACKSPACE:
        if fPreset then
          Leave
        else
        begin
          fReady := false;
          Dec(fCount);
        end;
    end;
    Exit;
  end;

  case K of
    SDLK_LEFT, SDLK_UP: Move(-1);
    SDLK_RIGHT, SDLK_DOWN: Move(1);
    SDLK_HOME:
      begin
        fSel := ItemCount - 1;
        Move(1);
      end;
    SDLK_END: fSel := ItemCount - 1;
    SDLK_RETURN: Choose;
    SDLK_S: if CanStop then fReady := true;
    SDLK_E: if not IsNew(fSel) then EditSelected;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      if fCount > 0 then
        Dec(fCount)
      else
        Leave;
  end;
end;

procedure TScreenPlayers.Hovered(ID: integer);
begin
  if (ID < ItemCount) and not fReady and (Picked(ItemProfile(ID)) < 0) then
    fSel := ID;
end;

procedure TScreenPlayers.Clicked(ID: integer);
begin
  if ID >= ItemCount then
    Exit;
  if not fManage and fReady then
    Change;
  if Picked(ItemProfile(ID)) >= 0 then
    Exit;
  fSel := ID;
  if fManage then
    EditSelected
  else
    Choose;
end;

procedure TScreenPlayers.Wheel(Dir: integer);
begin
  if fManage then
  begin
    if Dir < 0 then Key(SDLK_UP) else Key(SDLK_DOWN);
  end
  else if not fReady and (fMics > 0) then
    Move(Dir);
end;

// ---------------------------------------------------------------- drawing

procedure TScreenPlayers.DrawPerson(I: integer; X, Y, Size: single);
var
  P: TProfile;
  Grow, Z, MidX, TagY: single;
  Mic, Focused: integer;
  Ring: TRGB;
  Name, Info, S: UTF8String;

  procedure Tag(const Text: UTF8String; const Col: TRGB);
  var
    W: single;
  begin
    W := TextW(Text, 28, wtBold) + 40;
    Box(MidX - W / 2, TagY, W, 46, 14, Col);
    TextMid(Text, MidX, TagY + 23, 28, wtBold, Black, 1, alCenter);
  end;

begin
  P := ItemProfile(I);
  Mic := -1;
  if not fManage then
    Mic := Picked(P);
  Focused := -1;
  if fManage or not fReady then
    Focused := fSel;
  if I >= Length(fGrow) then
    SetLength(fGrow, I + 8);
  fGrow[I] := fGrow[I] + (Ord(I = Focused) - fGrow[I]) * Limit01(Step * 16);
  Grow := 1 + 0.1 * fGrow[I];
  Z := Size * Grow;
  MidX := X + Size / 2;
  X := MidX - Z / 2;
  Y := Y + (Size - Z) / 2;

  if (I = Focused) or (Mic >= 0) then
  begin
    Ring := FocusColor;
    if Mic >= 0 then
      Ring := MicColor(Mic)
    else if not fManage then
      Ring := MicColor(fCount);
    Box(X - 16, Y - 16, Z + 32, Z + 32, Z * 0.22 + 16, Ring);
    Box(X - 8, Y - 8, Z + 16, Z + 16, Z * 0.22 + 8, Black);
  end;

  if IsNew(I) then
  begin
    Name := Tr('UI_NEW_PLAYER');
    Info := '';
    Portrait(nil, '+', X, Y, Z, White);
  end
  else if P = nil then
  begin
    Name := Tr('HUD_GUEST');
    Info := Tr('UI_NOT_SAVED');
    Portrait(nil, Name, X, Y, Z, RGB($474747));
  end
  else
  begin
    Name := P.Name;
    Info := SongsText(P.Songs);
    if P.Songs = 1 then
      Info := Tr('UI_SONGS_1');
    Portrait(P.Texture, FaceName(P.Name), X, Y, Z, P.Col);
  end;

  S := FitText(Name, Size + 50, 36 * Grow, wtBold);
  TextMid(S, MidX, Y + Z + 44, 36 * Grow, wtBold, White, 1, alCenter, 0.8);
  if (I = Focused) and (Info <> '') then
    TextMid(Info, MidX, Y + Z + 86, 28, wtLabel, White, 0.9 * fGrow[I], alCenter, 0.8);

  TagY := Y - 38;
  if Mic >= 0 then
    Tag(Format(Tr('HUD_MIC'), [Mic + 1]), MicColor(Mic))
  else if (I = Focused) and not fManage then
    Tag(Format(Tr('HUD_MIC'), [fCount + 1]), MicColor(fCount));
  Zone(X, Y, Z, Z + 70, I);
end;

procedure TScreenPlayers.DrawRow;
var
  I: integer;
  Visible, Target: single;
  Pass: integer;
begin
  Visible := (UIW - 95) / STEP_X;
  Target := Max(0, Min(fSel - 3, ItemCount - Visible));
  if fReady then
    Target := 0;
  if SDL_GetTicks - Shown < 50 then
    fScroll := Target;
  fScroll := fScroll + (Target - fScroll) * Limit01(Step * 14);
  // the focused one on top
  for Pass := 0 to 1 do
    for I := 0 to ItemCount - 1 do
      if (Pass = 1) = (I = fSel) then
        if (I - fScroll > -1.3) and (I - fScroll < Visible + 0.5) then
          DrawPerson(I, 108 + (I - fScroll) * STEP_X, 340, 250);
end;

procedure TScreenPlayers.DrawPages;
var
  I, Rows, FirstRow: integer;
  K, Target, Y: single;
begin
  K := (UIW - 2 * UIEdge) / 1728;
  Rows := (ItemCount + 5) div 6;
  FirstRow := Max(0, Min(fSel div 6 - 1, Rows - 2));
  Target := FirstRow;
  if SDL_GetTicks - Shown < 50 then
    fScroll := Target;
  fScroll := fScroll + (Target - fScroll) * Limit01(Step * 14);
  for I := 0 to ItemCount - 1 do
  begin
    Y := 250 + (I div 6 - fScroll) * 385;
    if (Y > 120) and (Y < 900) then
      DrawPerson(I, 96 + (I mod 6) * 295 * K, Y, 250 * K);
  end;
end;

procedure TScreenPlayers.DrawMic(Mic: integer; X, Y, W, H: single);
const
  Bars: array[0..7] of single = (0.5, 0.8, 1, 0.7, 0.95, 0.6, 0.85, 0.4);
var
  P: TProfile;
  I, N: integer;
  Size, TextX, TextSpace, BarH: single;
  Small, Info: UTF8String;
  Name: UTF8String;
  Missing, Chosen, Now: boolean;
  Volume: single;
begin
  Missing := (Mic > High(fMicState)) or not fMicState[Mic];
  Chosen := Mic < fCount;
  Now := not fReady and (Mic = fCount) and not Missing;
  if Now then
    Box(X - 5, Y - 5, W + 10, H + 10, 33, MicColor(Mic));
  Box(X, Y, W, H, 28, Black, 0.62 + 0.38 * Ord(Now));

  Size := H * 0.667;
  TextX := X + H * 0.2;
  P := nil;
  if Chosen then
    P := fPicks[Mic];
  if Missing then
  begin
    Box(TextX, Y + (H - Size) / 2, Size, Size, Size * 0.2, White, 0.14);
    MicIcon(TextX + Size * 0.23, Y + H / 2 - Size * 0.27, Size * 0.54, Mic);
  end
  else if Assigned(P) then
    Portrait(P.Texture, FaceName(P.Name), TextX, Y + (H - Size) / 2, Size, P.Col)
  else if Chosen then
    Portrait(nil, Tr('HUD_GUEST'), TextX, Y + (H - Size) / 2, Size, RGB($474747))
  else
  begin
    Box(TextX, Y + (H - Size) / 2, Size, Size, Size * 0.2, White, 0.14);
    TextMid('?', TextX + Size / 2, Y + H / 2, Size * 0.52, wtBlack, White, 1, alCenter);
  end;
  TextX := TextX + Size + H * 0.18;

  Small := Format(Tr('HUD_MIC'), [Mic + 1]);
  if Duet and not Missing then
    Small := Small + ', ' + PartName(Mic);
  Info := '';
  if Missing then
  begin
    Name := Tr('UI_MIC_NONE');
    Info := Tr('UI_MIC_PLUG');
  end
  else if Assigned(P) then
    Name := P.Name
  else if Chosen then
    Name := Tr('HUD_GUEST')
  else if Now then
    Name := Tr('UI_CHOOSING')
  else
    Name := Tr('UI_NEXT');

  // level: goes up at once and falls slowly
  TextSpace := X + W - H * 0.2 - TextX;
  if not Missing then
  begin
    Volume := 0;
    if Mic <= High(AudioInputProcessor.Sound) then
      Volume := AudioInputProcessor.Sound[Mic].MaxSampleVolume;
    if Volume > 0.002 then
      fMicHeard[Mic] := SDL_GetTicks;
    Volume := Limit01(Sqrt(Volume) * 1.3);
    if Volume > fLevel[Mic] then
      fLevel[Mic] := Volume
    else
      fLevel[Mic] := fLevel[Mic] + (Volume - fLevel[Mic]) * Limit01(Step * 8);
    if SDL_GetTicks - fMicHeard[Mic] > 5000 then
      Info := Tr('UI_MIC_SILENT');
    if (Info = '') or (H < 120) then
    begin
      N := 8;
      if W < 3.4 * H then
        N := 4; // the name needs the space
      TextSpace := TextSpace - N * 17 - 20;
      for I := 0 to N - 1 do
      begin
        BarH := Max(10, H * 0.48 * Bars[I] * fLevel[Mic]);
        Box(X + W - H * 0.2 - (N - I) * 17 + 7, Y + (H - BarH) / 2, 10, BarH, 5, MicColor(Mic));
      end;
    end;
  end;

  if H < 120 then
  begin
    TextMid(FitText(Name, TextSpace, 32, wtBold), TextX, Y + H / 2 - 16, 32, wtBold, White);
    TextMid(FitText(Small, TextSpace, 26, wtLabel), TextX, Y + H / 2 + 20, 26, wtLabel, White);
  end
  else if Info <> '' then
  begin
    TextMid(FitText(Small, TextSpace, 28, wtLabel), TextX, Y + 36, 28, wtLabel, White);
    TextMid(FitText(Name, TextSpace, 42, wtBold), TextX, Y + 80, 42, wtBold, White);
    TextMid(FitText(Info, TextSpace, 28, wtLabel), TextX, Y + 126, 28, wtLabel, White);
  end
  else
  begin
    TextMid(FitText(Small, TextSpace, 30, wtLabel), TextX, Y + 58, 30, wtLabel, White);
    TextMid(FitText(Name, TextSpace, 44, wtBold), TextX, Y + 106, 44, wtBold, White);
  end;
end;

procedure TScreenPlayers.DrawMics;
var
  I, N, Cols: integer;
  W, H, Top: single;
begin
  // mic 2 is always shown, so it is clear that two can sing
  N := Max(2, fMics);
  if fReady then
    N := Max(1, fCount);
  if fReady and (fCount = 1) and (fMics = 1) then
    N := 2;
  N := Min(N, IMaxPlayerCount);
  Cols := N;
  H := 168;
  Top := UIH - 128 - 168;
  if N = 1 then
    Cols := 2;
  if N > 3 then
  begin
    Cols := (N + 1) div 2;
    H := 92;
    Top := UIH - 110 - 2 * 92 - 18;
  end;
  W := (UIW - 2 * UIEdge - (Cols - 1) * 32) / Cols;
  for I := 0 to N - 1 do
    DrawMic(I, UIEdge + (I mod Cols) * (W + 32), Top + (I div Cols) * (H + 18), W, H);
end;

procedure TScreenPlayers.Say(var S: TSpoken);
var
  I: integer;
  P: TProfile;
  Text: UTF8String;
begin
  if not fManage and (fMics = 0) then
  begin
    if Length(AudioInputProcessor.DeviceList) > 0 then
    begin
      S.Place := Tr('UI_PT_NO_MIC');
      S.Part := Tr('UI_NO_MIC_3');
    end
    else
    begin
      S.Place := Tr('UI_NO_MIC');
      S.Part := Tr('UI_NO_MIC_1');
    end;
    AccAppend(S.Part, Tr('UI_NO_MIC_2'));
    Exit;
  end;

  if not fManage then
  begin
    // who has which microphone so far
    for I := 0 to fCount - 1 do
    begin
      Text := Format(Tr('HUD_MIC'), [I + 1]);
      if Duet then
        AccAppend(Text, PartName(I), ', ');
      if Assigned(fPicks[I]) then
        AccAppend(Text, fPicks[I].Name, ': ')
      else
        AccAppend(Text, Tr('HUD_GUEST'), ': ');
      AccAppend(S.Part, Text);
    end;
    // changes while somebody speaks, so only for those who ask
    for I := 0 to fMics - 1 do
      if (I <= High(fMicState)) and fMicState[I] and (SDL_GetTicks - fMicHeard[I] > 5000) then
        AccAppend(S.More, Format(Tr('HUD_MIC_SILENT'), [I + 1]));
    if fReady then
      Exit;
  end;

  P := ItemProfile(fSel);
  if IsNew(fSel) then
    Text := Tr('UI_NEW_PLAYER')
  else if P = nil then
  begin
    Text := Tr('HUD_GUEST');
    AccAppend(Text, Tr('UI_NOT_SAVED'), ', ');
  end
  else
  begin
    Text := P.Name;
    AccAppend(Text, SongsText(P.Songs), ', ');
  end;
  S.Focus := AccNth(Text, fSel + 1, ItemCount);
end;

procedure TScreenPlayers.Paint;
var
  Song: TSong;
begin
  if fManage then
  begin
    Headline(Tr('UI_PLAYERS'));
    DrawPages;
    if IsNew(fSel) then
      Hint(Tr('HUD_ENTER'), Tr('UI_NEW_PLAYER'), SDLK_RETURN)
    else
      Hint(Tr('HUD_ENTER'), Tr('UI_EDIT_PLAYER'), SDLK_RETURN);
    Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
    DrawHints;
    Exit;
  end;

  if (SDL_GetTicks div 500) <> ((SDL_GetTicks - Round(Step * 1000)) div 500) then
    CheckMics;

  Song := BackSong;
  if Singing.Medley then
  begin
    TextMid(Tr('UI_MEDLEY'), UIW - UIEdge, 113, 30, wtLabel, White, 1, alRight);
    TextMid(SongsText(PlaylistMedley.NumMedleySongs), UIW - UIEdge, 151, 30, wtLabel, White, 1, alRight);
  end
  else if Assigned(Song) then
    SongAtRight(Song);

  if fMics = 0 then
  begin
    // one may be there, but not in use
    if Length(AudioInputProcessor.DeviceList) > 0 then
    begin
      TextMid(Tr('UI_PT_NO_MIC'), UIEdge, 460, 76, wtBlack, White);
      TextMid(Tr('UI_NO_MIC_3'), UIEdge, 546, 40, wtLabel, White);
    end
    else
    begin
      TextMid(Tr('UI_NO_MIC'), UIEdge, 460, 76, wtBlack, White);
      TextMid(Tr('UI_NO_MIC_1'), UIEdge, 546, 40, wtLabel, White);
    end;
    TextMid(Tr('UI_NO_MIC_2'), UIEdge, 600, 40, wtLabel, White);
    Hint(Tr('HUD_ENTER'), Tr('UI_START_SILENT'), SDLK_RETURN);
    if Length(AudioInputProcessor.DeviceList) > 0 then
      Hint('S', Tr('UI_OPTIONS'), SDLK_S);
    Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
    DrawHints;
    Exit;
  end;

  if fReady then
    Headline(Tr('UI_READY'))
  else
    Headline(Format(Tr('UI_WHO'), [fCount + 1]));
  if (Profiles.Count = 0) and not fReady then
    TextMid(Tr('UI_FIRST_PLAYER'), UIEdge, 212, 34, wtLabel, White);

  DrawRow;
  DrawMics;

  if fReady then
  begin
    Hint(Tr('HUD_ENTER'), Tr('UI_START_SONG'), SDLK_RETURN);
    Hint('C', Tr('UI_CHANGE'), SDLK_C);
    if Duet then
    begin
      if fCount = 1 then
        Hint('D', Tr('UI_OTHER_PART'), SDLK_D)
      else
        Hint('D', Tr('UI_SWAP'), SDLK_D);
    end;
  end
  else
  begin
    if IsNew(fSel) then
      Hint(Tr('HUD_ENTER'), Tr('UI_NEW_PLAYER'), SDLK_RETURN)
    else
      Hint(Tr('HUD_ENTER'), Tr('HUD_CHOOSE'), SDLK_RETURN);
    if CanStop then
    begin
      if fCount = 1 then
        Hint('S', Tr('UI_ALONE'), SDLK_S)
      else
        Hint('S', Tr('UI_ENOUGH'), SDLK_S);
    end;
    if Assigned(ItemProfile(fSel)) then
      Hint('E', Tr('UI_EDIT_PLAYER'), SDLK_E);
  end;
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
  DrawHints;
end;

end.
