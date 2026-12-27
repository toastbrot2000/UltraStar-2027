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
// every setting on one page. What can be decided for everybody is not here,
// rare things are only in config.ini (see README.md).
unit UScreenSettings;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  URecord,
  UUIScreen;

type
  TRowKind = (rkChoice, rkSlider, rkButton);

  TSettingRow = record
    Kind: TRowKind;
    ID: integer;
    Group, Name, Value, Info: UTF8String;
    Pos, Count: integer; // which of the values
  end;

  // one channel of a device; a SingStar adapter has a microphone on each
  TSettingMic = record
    Device: TAudioInputDevice;
    Channel: integer;
    Buffer: TCaptureBuffer;
    Level: single;   // 0..1, falls slowly
    Before: integer; // who sang here when the row was chosen
  end;

  TScreenSettings = class(TUIScreen)
    private
      fRows: array of TSettingRow;
      fMics: array of TSettingMic;
      fSel: integer;        // ID of the row
      fScroll: single;
      fChanged: cardinal;   // when something was changed that is not saved yet, 0 = nothing
      fNextScan: cardinal;
      fFolders: boolean;    // the list of the song folders is open
      fFolder: integer;
      fFoldersChanged: boolean;
      fNote: UTF8String;    // answer to a button
      fHidden: integer;     // hidden players
      procedure Build;
      procedure Add(Kind: TRowKind; ID: integer; const Group, Name, Value, Info: UTF8String; Pos: integer = 0; Count: integer = 0);
      function Row: integer; // index of the chosen one
      procedure Select(ID: integer);
      procedure Change(Dir: integer);
      procedure SetPos(ID, Pos: integer);
      procedure Press;
      procedure Store;
      procedure OpenMics;
      procedure CloseMics;
      procedure CheckDevices;
      procedure Assign(Mic, Singer: integer);
      function SingerOf(Mic: integer): integer;
      function MicName(Mic: integer): UTF8String;
      function MaxSinger: integer;
      procedure KeyFolders(K: cardinal);
      procedure AddFolder;
      procedure DrawRows;
      procedure DrawLevel(const Mic: TSettingMic; Singer: integer; X, MidY, W: single; Dark: boolean);
      procedure DrawFolders;
    protected
      procedure Paint; override;
      procedure Key(K: cardinal); override;
      procedure Say(var S: TSpoken); override;
      procedure Clicked(ID: integer); override;
      procedure Wheel(Dir: integer); override;
    public
      constructor Create; override;
      procedure OnShow; override;
      procedure OnHide; override;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  ActiveX,
  ShlObj,
  {$ENDIF}
  UAccessibility,
  sdl2,
  Math,
  StrUtils,
  SysUtils,
  UCanvas,
  UCommon,
  UGraphic,
  UIni,
  UMusic,
  UPath,
  UPathUtils,
  UPhone,
  UProfiles,
  UUpdate,
  USetups,
  USongs;

const
  siSensitivity = 1;
  siSync = 2;
  siPicture = 3;
  siVoice = 4;
  siMusic = 5;
  siSounds = 6;
  siOutput = 7;
  siFullScreen = 8;
  siDisplay = 9;
  siCalm = 10;
  siLanguage = 11;
  siFolders = 12;
  siHidden = 13;
  siKeys = 14;
  siAbout = 15;
  siNoMic = 16;
  siPhone = 17;
  siUpdates = 18;
  siMic = 100; // the first of them

  ROW_H = 66;
  GROUP_GAP = 30;
  TOP_Y = 190;
  BOTTOM_Y = 964;
  NAME_X = 420;  // from the left edge of the groups
  LIST_W = 1728;
  SLIDER_W = 300;
  LEVEL_W = 240;
  DELAY_STEP = 10;

  // zones: the row, and what is inside of it
  zoLess = 1000;
  zoMore = 2000;
  zoSlider = 3000; // + 100 * ID + value
  zoFolder = 50000;

function SDL_OpenURL(Url: PAnsiChar): integer; cdecl; external SDL_LibName;

constructor TScreenSettings.Create;
begin
  inherited;
  Back := bdRead;
  fSel := siSync;
end;

procedure TScreenSettings.OnShow;
var
  I, Kept: integer;
  Used: boolean;
begin
  inherited;
  fFolders := false;
  fNote := '';
  fChanged := 0;
  fHidden := Profiles.HiddenCount;
  NewInputDevices; // from now on only changes count
  RefreshAudioInputDevices(aimFull);
  OpenMics;
  Build;
  fScroll := 0;
  // the music plays again if its volume is selected
  Kept := fSel;
  fSel := -1;
  // without a microphone in use that is the first thing to do
  Used := false;
  for I := 0 to High(fMics) do
    Used := Used or (SingerOf(I) > 0);
  if (Length(fMics) > 0) and not Used then
    Kept := siMic;
  Select(Kept);
end;

procedure TScreenSettings.OnHide;
begin
  inherited;
  CloseMics;
  Store;
end;

procedure TScreenSettings.Store;
begin
  if fChanged <> 0 then
    Ini.Save;
  fChanged := 0;
end;

// ---------------------------------------------------------------- microphones

procedure TScreenSettings.OpenMics;
var
  I, C, N: integer;
  Device: TAudioInputDevice;
begin
  CloseMics;
  for I := 0 to High(AudioInputProcessor.DeviceList) do
  begin
    Device := AudioInputProcessor.DeviceList[I];
    if Device = nil then
      Continue;
    for C := 0 to High(Ini.InputDeviceConfig[Device.CfgIndex].ChannelToPlayerMap) do
    begin
      N := Length(fMics);
      SetLength(fMics, N + 1);
      fMics[N].Device := Device;
      fMics[N].Channel := C;
      fMics[N].Level := 0;
      fMics[N].Buffer := TCaptureBuffer.Create;
      fMics[N].Buffer.Clear;
      Device.LinkCaptureBuffer(C, fMics[N].Buffer);
    end;
    Device.Start;
  end;
  for I := 0 to High(fMics) do
    fMics[I].Before := SingerOf(I);
end;

procedure TScreenSettings.CloseMics;
var
  I: integer;
begin
  for I := 0 to High(fMics) do
  begin
    if fMics[I].Channel = 0 then
      fMics[I].Device.Stop;
    fMics[I].Device.LinkCaptureBuffer(fMics[I].Channel, nil);
    fMics[I].Buffer.Free;
  end;
  SetLength(fMics, 0);
end;

// a microphone that is plugged in now appears by itself
procedure TScreenSettings.CheckDevices;
begin
  if SDL_GetTicks < fNextScan then
    Exit;
  fNextScan := SDL_GetTicks + 1500;
  if not NewInputDevices then
    Exit;
  CloseMics; // they belong to the old list
  RefreshAudioInputDevices(aimFull);
  OpenMics;
end;

function TScreenSettings.SingerOf(Mic: integer): integer;
begin
  with fMics[Mic] do
    Result := Ini.InputDeviceConfig[Device.CfgIndex].ChannelToPlayerMap[Channel];
end;

function TScreenSettings.MicName(Mic: integer): UTF8String;
begin
  with fMics[Mic] do
  begin
    Result := ShortDeviceName(Device.Name);
    if Result = DEFAULT_SOURCE_NAME then
      Result := Tr('UI_SET_MIC_DEFAULT');
    case Length(Ini.InputDeviceConfig[Device.CfgIndex].ChannelToPlayerMap) of
      0, 1: ;
      2:
        if Channel = 0 then
          Result := Result + ', ' + Tr('UI_SET_LEFT')
        else
          Result := Result + ', ' + Tr('UI_SET_RIGHT');
      else
        Result := Result + ', ' + IntToStr(Channel + 1);
    end;
  end;
end;

function TScreenSettings.MaxSinger: integer;
var
  I: integer;
begin
  Result := EnsureRange(Length(fMics), 2, 6);
  for I := 0 to High(fMics) do
    Result := Max(Result, SingerOf(I));
end;

// nobody has two microphones: whoever had this one before gets the other
procedure TScreenSettings.Assign(Mic, Singer: integer);
var
  I, Who: integer;
begin
  for I := 0 to High(fMics) do
  begin
    Who := fMics[I].Before;
    if I = Mic then
      Who := Singer
    else if (Singer <> CHANNEL_OFF) and (Who = Singer) then
      Who := fMics[Mic].Before;
    with fMics[I] do
      Ini.InputDeviceConfig[Device.CfgIndex].ChannelToPlayerMap[Channel] := Who;
  end;
end;

// ---------------------------------------------------------------- rows

procedure TScreenSettings.Add(Kind: TRowKind; ID: integer; const Group, Name, Value, Info: UTF8String; Pos, Count: integer);
var
  N: integer;
begin
  N := Length(fRows);
  SetLength(fRows, N + 1);
  fRows[N].Kind := Kind;
  fRows[N].ID := ID;
  fRows[N].Group := Group;
  fRows[N].Name := Name;
  fRows[N].Value := Value;
  fRows[N].Info := Info;
  fRows[N].Pos := Pos;
  fRows[N].Count := Count;
end;

procedure TScreenSettings.Build;
var
  I, Singer: integer;
  Group, S: UTF8String;

  function OnOff(On_: boolean): UTF8String;
  begin
    if On_ then
      Result := Tr('UI_SET_ON')
    else
      Result := Tr('UI_SET_OFF');
  end;

  // "Deutsch (German)"
  function LanguageName: UTF8String;
  begin
    Result := ILanguageTranslated[Ini.Language];
    if Pos(' (', Result) > 0 then
      Result := Copy(Result, 1, Pos(' (', Result) - 1);
  end;

begin
  SetLength(fRows, 0);

  Group := Tr('UI_SET_MICS');
  for I := 0 to High(fMics) do
  begin
    Singer := SingerOf(I);
    if Singer = CHANNEL_OFF then
      S := Tr('UI_SET_UNUSED')
    else
      S := Format(Tr('UI_SET_SINGER'), [Singer]);
    Add(rkChoice, siMic + I, Group, MicName(I), S, Tr('UI_SET_MIC_INFO'), Singer, MaxSinger + 1);
  end;
  if Length(fMics) = 0 then
    Add(rkButton, siNoMic, Group, Tr('UI_NO_MIC'), '', Tr('UI_SET_NO_MIC_INFO'))
  else
    Add(rkChoice, siSensitivity, Group, Tr('UI_SET_SENSITIVITY'), Tr('UI_SET_SENSE_' + IntToStr(Ini.GetSensitivity)),
      Tr('UI_SET_SENSITIVITY_INFO'), Ini.GetSensitivity - 1, Length(SENSITIVITY));

  Group := Tr('UI_SET_TIMING');
  Add(rkButton, siSync, Group, Tr('UI_SET_SYNC'), Tr('UI_SET_SYNC_VALUE'), Tr('UI_SET_SYNC_INFO'));
  Add(rkChoice, siPicture, Group, Tr('UI_SET_PICTURE'), Format(Tr('UI_SYNC_DELAY'), [Ini.AVDelay]), Tr('UI_SET_PICTURE_INFO'),
    (Ini.AVDelay + DELAY_MAX) div DELAY_STEP, 2 * DELAY_MAX div DELAY_STEP + 1);
  Add(rkChoice, siVoice, Group, Tr('UI_SET_VOICE'), Format(Tr('UI_SYNC_DELAY'), [Ini.MicDelay]), Tr('UI_SET_VOICE_INFO'),
    Ini.MicDelay div DELAY_STEP, DELAY_MAX div DELAY_STEP + 1);

  Group := Tr('UI_SET_SOUND');
  Add(rkSlider, siMusic, Group, Tr('UI_SET_MUSIC'), IntToStr(Ini.AudioVolume) + ' %', Tr('UI_SET_MUSIC_INFO'), Ini.AudioVolume div 5, 21);
  Add(rkSlider, siSounds, Group, Tr('UI_SET_SOUNDS'), IntToStr(Ini.SfxVolume) + ' %', Tr('UI_SET_SOUNDS_INFO'), Ini.SfxVolume div 5, 21);
  S := ShortDeviceName(SoundOutput);
  if S <> '' then
    Add(rkButton, siOutput, Group, Tr('UI_SET_OUTPUT'), S, Tr('UI_SET_OUTPUT_INFO'));

  Group := Tr('UI_SET_SCREEN');
  Add(rkChoice, siFullScreen, Group, Tr('UI_SET_FULL'), OnOff(Ini.FullScreen), Tr('UI_SET_FULL_INFO'), Ord(Ini.FullScreen), 2);
  if SDL_GetNumVideoDisplays > 1 then
    Add(rkChoice, siDisplay, Group, Tr('UI_SET_DISPLAY'), IntToStr(Ini.Display + 1) + ': ' + SDL_GetDisplayName(Ini.Display),
      Tr('UI_SET_DISPLAY_INFO'), Ini.Display, SDL_GetNumVideoDisplays);
  Add(rkChoice, siCalm, Group, Tr('UI_SET_CALM'), OnOff(Ini.Calm), Tr('UI_SET_CALM_INFO'), Ord(Ini.Calm), 2);

  Group := Tr('UI_SET_GAME');
  Add(rkChoice, siLanguage, Group, Tr('UI_SET_LANGUAGE'), LanguageName, '', Ini.Language, Length(ILanguage));
  Add(rkChoice, siPhone, Group, Tr('UI_SET_PHONE'), OnOff(Ini.Phone > 0), Tr('UI_SET_PHONE_INFO'), Ini.Phone, 2);
  if Update.Possible then
    Add(rkChoice, siUpdates, Group, Tr('UI_SET_UPDATES'), OnOff(Ini.Updates > 0), Tr('UI_SET_UPDATES_INFO'), Ini.Updates, 2);
  if SongPaths.Count = 1 then
    S := (SongPaths[0] as IPath).ToUTF8
  else
    S := Format(Tr('UI_SET_FOLDERS_COUNT'), [SongPaths.Count]);
  Add(rkButton, siFolders, Group, Tr('UI_SET_FOLDERS'), S, Tr('UI_SET_FOLDERS_INFO'));
  if fHidden > 0 then
    Add(rkButton, siHidden, Group, Tr('UI_SET_HIDDEN'), IntToStr(fHidden), Tr('UI_SET_HIDDEN_INFO'));
  Add(rkButton, siKeys, Group, Tr('HUD_KEYS'), '', '');
  Add(rkButton, siAbout, Group, Tr('UI_SET_ABOUT'), '', '');
end;

function TScreenSettings.Row: integer;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to High(fRows) do
    if fRows[I].ID = fSel then
      Exit(I);
end;

procedure TScreenSettings.Select(ID: integer);
var
  I: integer;
begin
  if ID = fSel then
    Exit;
  fSel := ID;
  fNote := '';
  for I := 0 to High(fMics) do
    fMics[I].Before := SingerOf(I);
  // something to hear while the volume is set
  if (fSel = siMusic) and (Length(CatSongs.Song) > 0) then
    Preview.Choose(CatSongs.Song[EnsureRange(CatSongs.Selected, 0, High(CatSongs.Song))])
  else
    Preview.Stop;
end;

procedure TScreenSettings.Change(Dir: integer);
begin
  with fRows[Row] do
    if Count > 1 then
      SetPos(ID, EnsureRange(Pos + Dir, 0, Count - 1));
end;

procedure TScreenSettings.SetPos(ID, Pos: integer);
var
  I: integer;
begin
  for I := 0 to High(fRows) do
    if (fRows[I].ID = ID) and (fRows[I].Pos = Pos) then
      Exit;
  case ID of
    siSensitivity: Ini.SetSensitivity(Pos + 1);
    siPicture: Ini.AVDelay := Pos * DELAY_STEP - DELAY_MAX;
    siVoice: Ini.MicDelay := Pos * DELAY_STEP;
    siMusic: SetAudioVolumePercent(Pos * 5);
    siSounds: SetSfxVolumePercent(Pos * 5);
    siFullScreen:
      SwitchFullScreen(Pos = 1);
    siDisplay:
      begin
        Ini.Display := Pos;
        ApplyFullScreen;
      end;
    siCalm: Ini.Calm := Pos = 1;
    siPhone:
      begin
        Ini.Phone := Pos;
        Phone.Apply;
      end;
    siUpdates:
      begin
        Ini.Updates := Pos;
        Update.Apply;
      end;
    siLanguage:
      begin
        Ini.Language := Pos;
        Ini.UseLanguage;
      end;
    else
      if (ID >= siMic) and (ID <= siMic + High(fMics)) then
        Assign(ID - siMic, Pos);
  end;
  fChanged := SDL_GetTicks;
  if ID <> siMusic then
    AudioPlayback.PlaySound(SoundLib.Option);
end;

procedure TScreenSettings.Press;
begin
  case fSel of
    siSync:
      begin
        ScreenSync.Open(@ScreenSettings, false);
        FadeTo(@ScreenSync, SoundLib.Start);
      end;
    siOutput: SDL_OpenURL('ms-settings:sound');
    siFolders:
      begin
        fFolders := true;
        fFolder := 0;
        fFoldersChanged := false;
        AudioPlayback.PlaySound(SoundLib.Start);
      end;
    siHidden:
      begin
        fNote := Format(Tr('UI_SET_HIDDEN_DONE'), [Profiles.ShowHidden]);
        fHidden := 0;
        fSel := siFolders;
        AudioPlayback.PlaySound(SoundLib.Start);
      end;
    siKeys:
      begin
        ScreenKeys.Open(@ScreenSettings);
        FadeTo(@ScreenKeys, SoundLib.Start);
      end;
    siAbout: FadeTo(@ScreenAbout, SoundLib.Start);
    else
      // Enter goes round where there are only a few values
      with fRows[Row] do
        if (Kind = rkChoice) and (Count > 1) and (Count < 10) then
          SetPos(ID, (Pos + 1) mod Count);
  end;
end;

procedure TScreenSettings.Key(K: cardinal);
begin
  if fFolders then
  begin
    KeyFolders(K);
    Exit;
  end;
  case K of
    SDLK_UP: Select(fRows[(Row + High(fRows)) mod Length(fRows)].ID);
    SDLK_DOWN: Select(fRows[(Row + 1) mod Length(fRows)].ID);
    SDLK_HOME, SDLK_PAGEUP: Select(fRows[0].ID);
    SDLK_END, SDLK_PAGEDOWN: Select(fRows[High(fRows)].ID);
    SDLK_LEFT: Change(-1);
    SDLK_RIGHT: Change(1);
    SDLK_RETURN, SDLK_SPACE: Press;
    SDLK_ESCAPE, SDLK_BACKSPACE: FadeTo(@ScreenMain, SoundLib.Back);
  end;
end;

procedure TScreenSettings.Wheel(Dir: integer);
begin
  if fFolders then
    fFolder := EnsureRange(fFolder + Dir, 0, SongPaths.Count)
  else
    Select(fRows[EnsureRange(Row + Dir, 0, High(fRows))].ID);
end;

procedure TScreenSettings.Clicked(ID: integer);
var
  Again: boolean;
begin
  if fFolders then
  begin
    if ID >= zoFolder then
    begin
      fFolder := ID - zoFolder;
      KeyFolders(SDLK_RETURN);
    end
    else if ID <> -1 then
      KeyFolders(SDLK_ESCAPE);
    Exit;
  end;
  if ID >= zoSlider then
  begin
    Select((ID - zoSlider) div 100);
    SetPos((ID - zoSlider) div 100, (ID - zoSlider) mod 100);
  end
  else if ID = zoMore then
    Change(1)
  else if ID = zoLess then
    Change(-1)
  else if ID >= 0 then
  begin
    Again := ID = fSel;
    Select(ID);
    if Again or (fRows[Row].Kind = rkButton) then
      Press;
  end;
end;

// ---------------------------------------------------------------- folders

procedure TScreenSettings.KeyFolders(K: cardinal);
begin
  case K of
    SDLK_UP: fFolder := Max(0, fFolder - 1);
    SDLK_DOWN: fFolder := Min(SongPaths.Count, fFolder + 1);
    SDLK_RETURN:
      if fFolder = SongPaths.Count then
        AddFolder
      else
        SDL_OpenURL(PAnsiChar(AnsiString('file:///' + StringReplace((SongPaths[fFolder] as IPath).ToUTF8, '\', '/', [rfReplaceAll]))));
    SDLK_DELETE:
      if (fFolder < SongPaths.Count) and Ini.RemoveSongFolder(fFolder) then
      begin
        fFoldersChanged := true;
        AudioPlayback.PlaySound(SoundLib.Back);
      end;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      begin
        fFolders := false;
        AudioPlayback.PlaySound(SoundLib.Back);
        if fFoldersChanged then
          RequestSongReload;
      end;
  end;
end;

procedure TScreenSettings.AddFolder;
{$IFDEF MSWINDOWS}
var
  Info: TBrowseInfoW;
  Item: PItemIDList;
  Name: array[0..MAX_PATH] of WideChar;
  Title: UnicodeString;
begin
  if SysUtils.GetEnvironmentVariable('USDX_HIDDEN') <> '' then // nobody could close it
    Exit;
  CoInitialize(nil);
  FillChar(Info, SizeOf(Info), 0);
  FillChar(Name, SizeOf(Name), 0);
  Title := UTF8Decode(Tr('UI_SET_FOLDER_ADD'));
  Info.hwndOwner := GetActiveWindow;
  Info.lpszTitle := PWideChar(Title);
  Info.ulFlags := BIF_RETURNONLYFSDIRS or BIF_NEWDIALOGSTYLE;
  SDL_ShowCursor(1);
  Item := SHBrowseForFolderW(@Info);
  if Item <> nil then
  begin
    if SHGetPathFromIDListW(Item, @Name[0]) then
      fFoldersChanged := Ini.AddSongFolder(Path(UTF8Encode(UnicodeString(PWideChar(@Name[0]))))) or fFoldersChanged;
    CoTaskMemFree(Item);
  end;
  CoUninitialize;
end;
{$ELSE}
begin
end;
{$ENDIF}

procedure TScreenSettings.DrawFolders;
const
  RH = 76;
  MAX_ROWS = 9;
var
  I, Rows, First: integer;
  Y: single;

  // the end says more than the beginning
  function Short(const S: UTF8String): UTF8String;
  begin
    Result := FitEnd(S, PANEL_W - 160, 34, wtLabel);
    if Result <> S then
      Result := UTF8Encode(WideString(WideChar($2026))) + Result;
  end;

begin
  Box(0, 0, UIW, UIH, 0, Black, 0.5);
  Rows := Min(SongPaths.Count + 1, MAX_ROWS);
  First := EnsureRange(fFolder - Rows div 2, 0, SongPaths.Count + 1 - Rows);
  Y := Panel(Tr('UI_SET_FOLDERS'), Rows, RH) - First * RH;
  for I := First to First + Rows - 1 do
    if I < SongPaths.Count then
      PanelRow(Y + I * RH, RH, fFolder = I, Short((SongPaths[I] as IPath).RemovePathDelim.ToUTF8), '', zoFolder + I)
    else
      PanelRow(Y + I * RH, RH, fFolder = I, Tr('UI_SET_FOLDER_ADD'), '', zoFolder + I);
  if fFolder < SongPaths.Count then
  begin
    Hint(Tr('HUD_ENTER'), Tr('UI_SET_FOLDER_OPEN'), SDLK_RETURN);
    if Ini.OwnSongFolder(fFolder) then
      Hint(Tr('UI_CAP_DELETE'), Tr('UI_SET_FOLDER_REMOVE'), SDLK_DELETE);
  end
  else
    Hint(Tr('HUD_ENTER'), Tr('HUD_CHOOSE'), SDLK_RETURN);
  Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
end;

// ---------------------------------------------------------------- drawing

// what the microphone hears now; left of the mark it does not count
procedure TScreenSettings.DrawLevel(const Mic: TSettingMic; Singer: integer; X, MidY, W: single; Dark: boolean);
var
  Ground, Col: TRGB;
begin
  Ground := White;
  if Dark then
    Ground := Black;
  Col := Ground;
  if Singer <> CHANNEL_OFF then
  begin
    Col := MicColor(Singer - 1);
    if Dark then
      Col := MixRGB(Col, Black, 0.25);
  end;
  Box(X, MidY - 6, W, 12, 6, Ground, 0.22);
  if Mic.Level > 0.02 then
    Box(X, MidY - 6, Max(12, W * Min(1, Mic.Level)), 12, 6, Col);
  Box(X + W * Sqrt(Ini.MicThreshold) - 2, MidY - 14, 4, 28, 2, Ground, 0.9);
end;

procedure TScreenSettings.DrawRows;
const
  VALUE_W = 350; // of a microphone, so that the levels stand below each other
var
  I, K, N, Sel: integer;
  Side: UTF8String;
  X, W, Y, MidY, Right, ValueW, NameW, Total, Area, Wanted, A: single;
  Tops: array of single;
  Col: TRGB;

  procedure Arrow(AX: single; Left, Possible: boolean);
  var
    S: UTF8String;
    Alpha: single;
  begin
    if Left then
      S := UTF8Encode(WideString(WideChar($2039)))
    else
      S := UTF8Encode(WideString(WideChar($203A)));
    Alpha := 0.3;
    if Possible then
      Alpha := 1;
    TextMid(S, AX, MidY - 4, 44, wtBold, Col, Alpha, alCenter);
  end;

begin
  W := Min(LIST_W, UIW - 2 * UIEdge) - NAME_X;
  X := UIEdge + NAME_X;
  Sel := Row;
  Tops := nil;
  SetLength(Tops, Length(fRows));
  Total := 0;
  for I := 0 to High(fRows) do
  begin
    if (I > 0) and (fRows[I].Group <> fRows[I - 1].Group) then
      Total := Total + GROUP_GAP;
    Tops[I] := Total;
    Total := Total + ROW_H;
  end;
  Area := BOTTOM_Y - TOP_Y;
  // the chosen row keeps a neighbor on both sides
  Wanted := EnsureRange(fScroll, Tops[Min(High(fRows), Sel + 1)] + ROW_H - Area, Tops[Max(0, Sel - 1)]);
  Wanted := EnsureRange(Wanted, 0, Max(0, Total - Area));
  if Ini.Calm or (SDL_GetTicks - Shown < 100) then
    fScroll := Wanted
  else
    fScroll := fScroll + (Wanted - fScroll) * Limit01(Step * 16);

  for I := 0 to High(fRows) do
  begin
    Y := TOP_Y + Tops[I] - fScroll;
    // rows at the edge fade out instead of being cut
    A := Min(Limit01((Y - TOP_Y) / ROW_H + 1), Limit01((BOTTOM_Y - Y) / ROW_H));
    A := A * A * A;
    if A <= 0.1 then
      Continue;
    MidY := Y + ROW_H / 2;
    if (I = 0) or (fRows[I].Group <> fRows[I - 1].Group) then
      TextMid(fRows[I].Group, UIEdge, MidY, 34, wtBold, White, A);
    Col := White;
    if A > 0.6 then
      Zone(X, Y, W, ROW_H, fRows[I].ID);
    if I = Sel then
    begin
      Box(X, Y + 2, W, ROW_H - 4, 16, White, A);
      Col := Black;
    end;
    Right := X + W - 28;
    with fRows[I] do
    begin
      if Kind = rkButton then
      begin
        ValueW := Min(W * 0.55, TextW(Value, 32));
        Right := Right - 46;
        if Value <> '' then
          TextMid(FitText(Value, ValueW + 1, 32, wtLabel), Right, MidY, 32, wtLabel, Col, A, alRight);
        ValueW := ValueW + 46;
      end
      else
      begin
        if (I = Sel) and (Count > 1) then
        begin
          Arrow(Right - 10, false, Pos < Count - 1);
          Zone(Right - 60, Y, 88, ROW_H, zoMore);
        end;
        Right := Right - 46;
        if Kind = rkSlider then
        begin
          TextMid(Value, Right, MidY, 32, wtLabel, Col, A, alRight);
          Right := Right - 110 - SLIDER_W;
          Box(Right, MidY - 5, SLIDER_W, 10, 5, Col, 0.25 * A);
          Box(Right, MidY - 5, Max(10, SLIDER_W * Pos / (Count - 1)), 10, 5, Col, A);
          for N := 0 to Count - 1 do
            Zone(Right + (N - 0.5) * SLIDER_W / (Count - 1), Y, SLIDER_W / (Count - 1), ROW_H, zoSlider + 100 * ID + N);
          ValueW := 110 + SLIDER_W;
        end
        else
        begin
          ValueW := Min(W * 0.45, TextW(Value, 32));
          TextMid(FitText(Value, ValueW + 1, 32, wtLabel), Right, MidY, 32, wtLabel, Col, A, alRight);
          Right := Right - ValueW;
        end;
        if (I = Sel) and (Count > 1) then
        begin
          Arrow(Right - 32, true, Pos > 0);
          Zone(Right - 76, Y, 70, ROW_H, zoLess);
        end;
        ValueW := ValueW + 46 + 60;
      end;
      NameW := W - ValueW - 76;
      if ID >= siMic then
      begin
        NameW := W - VALUE_W - LEVEL_W - 76;
        DrawLevel(fMics[ID - siMic], SingerOf(ID - siMic), X + W - VALUE_W - LEVEL_W, MidY, LEVEL_W, I = Sel);
      end;
      // the side of a device with two microphones is at the end
      K := RPos(', ', Name);
      Side := '';
      if (ID >= siMic) and (K > 0) and (TextW(Name, 34) > NameW) then
      begin
        Side := Copy(Name, K, Length(Name));
        Name := Copy(Name, 1, K - 1);
      end;
      TextMid(FitText(Name, NameW - TextW(Side, 34), 34, wtLabel) + Side, X + 28, MidY, 34, wtLabel, Col, A);
    end;
  end;

  if Total > Area then
  begin
    Box(UIW - UIEdge + 24, TOP_Y, 6, Area, 3, White, 0.18);
    Box(UIW - UIEdge + 24, TOP_Y + Area * fScroll / Total, 6, Area * Area / Total, 3, White, 0.8);
  end;
end;

procedure TScreenSettings.Say(var S: TSpoken);
begin
  if fFolders then
    Exit; // the panel says it
  S.Part := fRows[Row].Group;
  S.Focus := fRows[Row].Name;
  AccAppend(S.Focus, fRows[Row].Value, ': ');
  S.Note := fNote;
  S.More := fRows[Row].Info;
end;

procedure TScreenSettings.Paint;
const
  HINTS_W = 560;
var
  I: integer;
  Info: UTF8String;
begin
  CheckDevices;
  for I := 0 to High(fMics) do
    fMics[I].Level := Max(Sqrt(fMics[I].Buffer.MaxSampleVolume), fMics[I].Level - Step * 1.2);
  if (fChanged <> 0) and (SDL_GetTicks - fChanged > 1000) then
    Store;
  Build;

  Headline(Tr('UI_SETTINGS'));
  DrawRows;
  if fFolders then
    DrawFolders
  else
  begin
    Info := fRows[Row].Info;
    if fNote <> '' then
      Info := fNote;
    if fRows[Row].Kind <> rkButton then
      Hint(Arrows, Tr('UI_SET_CHANGE'), SDLK_RIGHT)
    else if fRows[Row].ID <> siNoMic then
      Hint(Tr('HUD_ENTER'), Tr('HUD_CHOOSE'), SDLK_RETURN);
    Hint('Esc', Tr('UI_BACK'), SDLK_ESCAPE);
    TextMid(FitText(Info, UIW - 2 * UIEdge - HINTS_W, 28, wtLabel), UIEdge, 1030, 28, wtLabel, White, 0.9);
  end;
  DrawHints;
end;

end.
