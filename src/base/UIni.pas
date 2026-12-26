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
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *}

unit UIni;

{* The settings. Three kinds of values are kept here:
 *  - what the settings screen offers (language, sound, picture, microphones, timing)
 *  - what the game remembers by itself (players, sorting, window)
 *  - a few for special cases, only to be changed in config.ini (see README.md)
 * Keys of older versions stay in the file untouched, they are just not read. *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  IniFiles,
  SysUtils,
  UCommon,
  ULog,
  UTextEncoding,
  UFilesystem,
  UPath;

type
  {**
   * TInputDeviceConfig stores the configuration for an input device.
   * Configurations will be stored in the InputDeviceConfig array.
   * Note that not all devices listed in InputDeviceConfig are active devices.
   * Some might be unplugged and hence unavailable.
   * Available devices are held in TAudioInputProcessor.DeviceList. Each
   * TAudioInputDevice listed there has a CfgIndex field which is the index to
   * its configuration in the InputDeviceConfig array.
   *}
  PInputDeviceConfig = ^TInputDeviceConfig;
  TInputDeviceConfig = record
    Name:               string;  //**< Name of the input device
    Latency:            integer; //**< Latency in ms, or LATENCY_AUTODETECT for default

    {**
     * Mapping of recording channels to players, e.g. ChannelToPlayerMap[0] = 2
     * maps the channel 0 (left) to player 2.
     * A player index of 0 (CHANNEL_OFF) means that the channel is not assigned
     * to any player (the channel is off).
     *}
    ChannelToPlayerMap: array of integer;
  end;

const
  CHANNEL_OFF = 0;         // for field ChannelToPlayerMap
  LATENCY_AUTODETECT = -1; // for field Latency

  // the game handles six singers, some older parts still count to twelve
  IMaxPlayerCount = 12;
  // Switch colors for players 2 and 4, since player 2 line color is used
  // for the second part in duet, and yellow (4) looks better than red (2)
  DefaultPlayerColors: array[0..IMaxPlayerCount-1] of integer = (1, 4, 3, 2, 5, 6, 7, 8, 9, 10, 11, 12);
  IPlayers:     array[0..4] of UTF8String = ('1', '2', '3', '4', '6');
  IPlayersVals: array[0..4] of integer    = ( 1 ,  2 ,  3 ,  4 ,  6 );

  IDifficulty:  array[0..2] of UTF8String = ('Easy', 'Medium', 'Hard');
  ISorting:     array[0..10] of UTF8String = ('Edition', 'Genre', 'Language', 'Folder', 'Title', 'Artist', 'Artist2', 'Year', 'Year Reversed', 'Decade', 'Playlist');

  // microphone sensitivity 1..5: quieter voices count from step to step
  SENSITIVITY: array[1..5] of single = (0.30, 0.20, 0.10, 0.05, 0.025);

  DELAY_MAX = 1000; // ms, for both timings

type
  TSortingType = (sEdition, sGenre, sLanguage, sFolder, sTitle, sArtist, sArtist2, sYear, sYearReversed, sDecade);

  TIni = class
    private
      fWindowChanged: boolean;
      function ReadIndex(const Values: array of UTF8String; F: TCustomIniFile; const Section, Key: string; Default: integer): integer;
      function ReadOn(F: TCustomIniFile; const Section, Key: string; Default: boolean): boolean;
      function ReadPercent(F: TCustomIniFile; const Section, Key: string; Default: integer): integer;
      procedure LoadMics(F: TCustomIniFile);
      procedure LoadSongPaths(F: TCustomIniFile);
      procedure LoadPicture(F: TCustomIniFile);
    public
      Filename:       IPath;

      // on the settings screen
      Language:       integer;  // in ILanguage
      AudioVolume:    integer;  // music, 0..100
      SfxVolume:      integer;  // sounds of the menu, 0..100
      FullScreen:     boolean;
      Display:        integer;  // which screen the game opens on, from 0
      Calm:           boolean;  // no effects that flash or fly around
      AVDelay:        integer;  // ms the sound comes later than the picture
      MicDelay:       integer;  // ms the voice comes later than the music
      MicThreshold:   single;   // quieter than this is no singing, 0..1
      InputDeviceConfig: array of TInputDeviceConfig;

      // remembered
      Name:           array[0..IMaxPlayerCount-1] of UTF8String;
      PlayerColor:    array[0..IMaxPlayerCount-1] of integer;
      SingColor:      array[0..IMaxPlayerCount-1] of integer; // of this song
      PlayerLevel:    array[0..IMaxPlayerCount-1] of integer;
      LastSingers:    string;    // profile numbers of the last song, see UProfiles
      PartyPlaylist:  UTF8String; // '' = all songs
      PartyLength:    integer;   // 0 short, 1 normal, 2 long
      Players:        integer;   // in IPlayersVals
      Sorting:        integer;
      WindowW, WindowH: integer;
      ScreenOnce:     boolean;   // full screen or not is from the command line, only for this time

      // only in config.ini
      Difficulty:     integer;
      Debug:          boolean;
      MaxFramerate:   integer;
      VideoEnabled:   boolean;   // off for weak computers
      VocalsVolume:   integer;   // for songs with a track without vocals
      AudioOutputBufferSize: integer; // samples, 0 = automatic
      PreferredCodecNames: string;
      SecondScreen:   integer;   // page for a second display, 0 = off
      Phone:          integer;   // phones may join in the home network, 0 = off
      Updates:        integer;   // look for new versions, 0 = never
      UpdateChecked:  string;    // the last day without a new one
      PhoneRelay:     string;    // [Phone] Relay: address of an own relay on the internet, empty = none
      PhoneRelayToken: string;   // [Phone] Token: the game's password there
      DefaultEncoding: TEncoding;

      procedure Load;
      procedure Save;     // everything on the settings screen
      procedure SaveMics;
      procedure SaveValue(const Section, Key, Value: string);
      function  AddSongFolder(const Folder: IPath): boolean;
      function  OwnSongFolder(Index: integer): boolean; // in config.ini, the others are always there
      function  RemoveSongFolder(Index: integer): boolean;

      procedure UseLanguage;
      function  GetSensitivity: integer;  // 1..5
      procedure SetSensitivity(Step: integer);
      procedure WindowResized(W, H: integer);
      procedure SaveWindow; // at the end
  end;

var
  Ini:       TIni;
  ILanguage: TUTF8StringDynArray; // filled by ULanguage
  ILanguageTranslated: TUTF8StringDynArray; // the name of each language in that language

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  {$ENDIF}
  sdl2,
  Math,
  UCommandLine,
  ULanguage,
  UPathUtils,
  UPlatform;

{$IFDEF MSWINDOWS}
function GetUserDefaultUILanguage: word; stdcall; external 'kernel32.dll';
{$ENDIF}

type
  // a folder without write access must not stop the game
  TSafeIniFile = class(TIniFile)
    private
      fFailed: boolean;
      procedure Failed(E: Exception);
    public
      procedure WriteString(const Section, Ident, Value: string); override;
      procedure DeleteKey(const Section, Ident: string); override;
  end;

procedure TSafeIniFile.Failed(E: Exception);
begin
  if not fFailed then
    Log.LogError('Could not write to config-file: ' + E.Message, 'TIni');
  fFailed := true;
end;

procedure TSafeIniFile.WriteString(const Section, Ident, Value: string);
begin
  if fFailed then
    Exit;
  try
    inherited WriteString(Section, Ident, Value);
  except
    on E: Exception do
      Failed(E);
  end;
end;

procedure TSafeIniFile.DeleteKey(const Section, Ident: string);
begin
  if fFailed then
    Exit;
  try
    inherited DeleteKey(Section, Ident);
  except
    on E: Exception do
      Failed(E);
  end;
end;

// ---------------------------------------------------------------- reading

function TIni.ReadIndex(const Values: array of UTF8String; F: TCustomIniFile; const Section, Key: string; Default: integer): integer;
begin
  Result := GetArrayIndex(Values, F.ReadString(Section, Key, ''), true);
  if Result < 0 then
    Result := Default;
end;

function TIni.ReadOn(F: TCustomIniFile; const Section, Key: string; Default: boolean): boolean;
var
  S: string;
begin
  S := LowerCase(Trim(F.ReadString(Section, Key, '')));
  if S = '' then
    Result := Default
  else
    Result := (S <> 'off') and (S <> '0');
end;

function TIni.ReadPercent(F: TCustomIniFile; const Section, Key: string; Default: integer): integer;
var
  S: string;
begin
  S := StringReplace(Trim(F.ReadString(Section, Key, '')), '%', '', []);
  if SameText(S, 'Off') then
    S := '0';
  Result := EnsureRange(StrToIntDef(Trim(S), Default), 0, 100);
end;

procedure TIni.LoadMics(F: TCustomIniFile);
var
  Keys: TStringList;
  Config: TInputDeviceConfig;
  K: string;
  I, Nr, C, Player: integer;
  Fixed: TFormatSettings;
begin
  InputDeviceConfig := nil;
  Keys := TStringList.Create;
  try
    F.ReadSection('Record', Keys);
    for K in Keys do
    begin
      if (Pos('DeviceName[', K) <> 1) or (K[Length(K)] <> ']') then
        Continue;
      Nr := StrToIntDef(Copy(K, 12, Length(K) - 12), -1);
      if Nr < 0 then
        Continue;
      // a microphone that is not plugged in keeps its place
      Config.Name := F.ReadString('Record', K, '');
      Config.Latency := F.ReadInteger('Record', Format('Latency[%d]', [Nr]), LATENCY_AUTODETECT);
      Config.ChannelToPlayerMap := nil;
      for C := 1 to 32 do
      begin
        Player := F.ReadInteger('Record', Format('Channel%d[%d]', [C, Nr]), CHANNEL_OFF);
        if (Player < 1) or (Player > IMaxPlayerCount) then
          Continue;
        SetLength(Config.ChannelToPlayerMap, C);
        Config.ChannelToPlayerMap[C - 1] := Player;
      end;
      SetLength(InputDeviceConfig, Length(InputDeviceConfig) + 1);
      InputDeviceConfig[High(InputDeviceConfig)] := Config;
    end;
  finally
    Keys.Free;
  end;

  // older versions made the signal louder in a second setting
  Fixed := DefaultFormatSettings;
  Fixed.DecimalSeparator := '.';
  K := StringReplace(Trim(F.ReadString('Record', 'Threshold', '10%')), '%', '', []);
  MicThreshold := EnsureRange(StrToFloatDef(K, 10, Fixed) / 100, 0.005, 0.9);
  K := F.ReadString('Record', 'MicBoost', 'Off');
  for I := 1 to 3 do
    if K = Format('+%ddB', [6 * I]) then
      MicThreshold := Max(0.005, MicThreshold / (1 shl I));
end;

procedure TIni.LoadSongPaths(F: TCustomIniFile);
var
  Keys: TStringList;
  K: string;
begin
  Keys := TStringList.Create;
  try
    F.ReadSection('Directories', Keys);
    for K in Keys do
      if Pos('SONGDIR', UpperCase(K)) = 1 then
        AddSongPath(Path(F.ReadString('Directories', K, '')), false);
  finally
    Keys.Free;
  end;
end;

procedure TIni.LoadPicture(F: TCustomIniFile);
var
  S: string;
  Mode: TSDL_DisplayMode;
begin
  // "On" was a real change of the video mode, "Borderless" is what everybody wants
  FullScreen := ReadOn(F, 'Graphics', 'FullScreen', true);
  Display := F.ReadInteger('Graphics', 'Display', 0);
  if (Display < 0) or (Display >= SDL_GetNumVideoDisplays()) then
    Display := 0;

  S := F.ReadString('Graphics', 'Resolution', '');
  if not ParseResolutionString(S, WindowW, WindowH) or (WindowW < 320) or (WindowH < 240) then
  begin
    WindowW := 1280;
    WindowH := 720;
  end;
  if (SDL_GetDesktopDisplayMode(Display, @Mode) = 0) and ((WindowW > Mode.w) or (WindowH > Mode.h)) then
  begin
    WindowW := Mode.w * 3 div 4;
    WindowH := Mode.h * 3 div 4;
  end;

  MaxFramerate := EnsureRange(F.ReadInteger('Graphics', 'MaxFramerate', 60), 10, 240);
  VideoEnabled := ReadOn(F, 'Graphics', 'VideoEnabled', true);
  PreferredCodecNames := F.ReadString('Graphics', 'PreferredCodecs', '');
end;

procedure TIni.Load;
var
  F: TMemIniFile;
  I: integer;
  Home: string;

begin
  if Params.ConfigFile.IsSet then
    Filename := Params.ConfigFile
  else
    Filename := Platform.GetGameUserPath().Append('config.ini');
  Log.LogStatus('Using config : ' + Filename.ToNative, 'Ini');

  F := TMemIniFile.Create(Filename.ToNative);
  try
    for I := 0 to IMaxPlayerCount - 1 do
    begin
      Name[I] := F.ReadString('Name', 'P' + IntToStr(I + 1), 'Player' + IntToStr(I + 1));
      PlayerColor[I] := F.ReadInteger('PlayerColor', 'P' + IntToStr(I + 1), DefaultPlayerColors[I]);
      SingColor[I] := PlayerColor[I];
      PlayerLevel[I] := EnsureRange(F.ReadInteger('PlayerLevel', 'P' + IntToStr(I + 1), 1), 0, 2);
    end;

    Home := 'English';
    {$IFDEF MSWINDOWS}
    if GetUserDefaultUILanguage() and $3FF = LANG_GERMAN then
      Home := 'German';
    {$ENDIF}
    Language := ReadIndex(ILanguage, F, 'Game', 'Language', -1);
    if (Language < 0) and (F.ReadString('Game', 'Language', '') <> '') then
      Home := 'English'; // one that is not there any more
    if Language < 0 then
      Language := Max(0, GetArrayIndex(ILanguage, Home));

    Players := ReadIndex(IPlayers, F, 'Game', 'Players', 0);
    Difficulty := ReadIndex(IDifficulty, F, 'Game', 'Difficulty', 1);
    Sorting := ReadIndex(ISorting, F, 'Game', 'Sorting', Ord(sArtist));
    Debug := ReadOn(F, 'Game', 'Debug', false);
    AVDelay := EnsureRange(F.ReadInteger('Game', 'AVDelay', 0), -DELAY_MAX, DELAY_MAX);
    MicDelay := EnsureRange(F.ReadInteger('Game', 'MicDelay', 140), 0, DELAY_MAX);
    LastSingers := F.ReadString('Game', 'LastSingers', '');
    PartyPlaylist := F.ReadString('Party', 'Playlist', '');
    PartyLength := EnsureRange(F.ReadInteger('Party', 'Length', 0), 0, 2);
    SecondScreen := F.ReadInteger('Game', 'SecondScreen', 1);
    Phone := EnsureRange(F.ReadInteger('Game', 'Phone', 0), 0, 1);
    Updates := EnsureRange(F.ReadInteger('Game', 'Updates', 1), 0, 1);
    UpdateChecked := F.ReadString('Game', 'UpdateChecked', '');
    PhoneRelay := Trim(F.ReadString('Phone', 'Relay', ''));
    PhoneRelayToken := Trim(F.ReadString('Phone', 'Token', ''));

    LoadPicture(F);
    // once this was called "EffectSing"
    Calm := ReadOn(F, 'Advanced', 'Calm', not ReadOn(F, 'Advanced', 'EffectSing', true));

    AudioVolume := ReadPercent(F, 'Sound', 'AudioVolume', 100);
    VocalsVolume := ReadPercent(F, 'Sound', 'VocalsVolume', 100);
    SfxVolume := ReadPercent(F, 'Sound', 'SfxVolume', 70);
    AudioOutputBufferSize := EnsureRange(StrToIntDef(F.ReadString('Sound', 'AudioOutputBufferSize', ''), 0), 0, 65536);
    LoadMics(F);

    LoadSongPaths(F);

    DefaultEncoding := ParseEncoding(F.ReadString('Lyrics', 'Encoding', ''), encAuto);
  finally
    F.Free;
  end;
  UseLanguage;
end;

// ---------------------------------------------------------------- writing

procedure WriteMics(F: TCustomIniFile);
var
  I, C, Player: integer;
  Fixed: TFormatSettings;
begin
  for I := 0 to High(Ini.InputDeviceConfig) do
    with Ini.InputDeviceConfig[I] do
    begin
      F.WriteString('Record', Format('DeviceName[%d]', [I + 1]), Name);
      F.WriteInteger('Record', Format('Latency[%d]', [I + 1]), Latency);
      for C := 0 to High(ChannelToPlayerMap) do
      begin
        Player := ChannelToPlayerMap[C];
        if (Player >= 1) and (Player <= IMaxPlayerCount) then
          F.WriteInteger('Record', Format('Channel%d[%d]', [C + 1, I + 1]), Player)
        else
          F.DeleteKey('Record', Format('Channel%d[%d]', [C + 1, I + 1]));
      end;
    end;
  Fixed := DefaultFormatSettings;
  Fixed.DecimalSeparator := '.';
  F.WriteString('Record', 'Threshold', FormatFloat('0.##', Ini.MicThreshold * 100, Fixed) + '%');
  F.WriteString('Record', 'MicBoost', 'Off'); // is part of the threshold now
end;

procedure TIni.SaveMics;
var
  F: TSafeIniFile;
begin
  F := TSafeIniFile.Create(Filename.ToNative);
  try
    F.CacheUpdates := true;
    WriteMics(F);
  finally
    F.Free;
  end;
end;

procedure TIni.Save;
const
  ON_OFF: array[boolean] of string = ('Off', 'On');
  SCREEN: array[boolean] of string = ('Off', 'Borderless');
var
  F: TSafeIniFile;
begin
  F := TSafeIniFile.Create(Filename.ToNative);
  try
    F.CacheUpdates := true;
    F.WriteString('Game', 'Language', ILanguage[Language]);
    F.WriteInteger('Game', 'AVDelay', AVDelay);
    F.WriteInteger('Game', 'MicDelay', MicDelay);
    if not ScreenOnce then
      F.WriteString('Graphics', 'FullScreen', SCREEN[FullScreen]);
    F.WriteInteger('Graphics', 'Display', Display);
    F.WriteString('Graphics', 'Resolution', BuildResolutionString(WindowW, WindowH));
    F.WriteString('Advanced', 'Calm', ON_OFF[Calm]);
    F.WriteInteger('Game', 'Phone', Phone);
    F.WriteInteger('Game', 'Updates', Updates);
    F.WriteInteger('Sound', 'AudioVolume', AudioVolume);
    F.WriteInteger('Sound', 'SfxVolume', SfxVolume);
    WriteMics(F);
  finally
    F.Free;
  end;
end;

procedure TIni.SaveValue(const Section, Key, Value: string);
var
  F: TSafeIniFile;
begin
  F := TSafeIniFile.Create(Filename.ToNative);
  try
    F.WriteString(Section, Key, Value);
  finally
    F.Free;
  end;
end;

// ---------------------------------------------------------------- song folders

function PlainPath(const Folder: IPath): UTF8String;
begin
  Result := Folder.GetAbsolutePath.RemovePathDelim.ToUTF8;
end;

// where it is in config.ini, '' = not there
function FolderKey(const Filename, Folder: IPath): string;
var
  F: TMemIniFile;
  Keys: TStringList;
  K, S: string;
begin
  Result := '';
  F := TMemIniFile.Create(Filename.ToNative);
  Keys := TStringList.Create;
  try
    F.ReadSection('Directories', Keys);
    for K in Keys do
    begin
      S := F.ReadString('Directories', K, '');
      if (Pos('SONGDIR', UpperCase(K)) = 1) and (S <> '') and SameText(PlainPath(Path(S)), PlainPath(Folder)) then
        Result := K;
    end;
  finally
    Keys.Free;
    F.Free;
  end;
end;

function TIni.AddSongFolder(const Folder: IPath): boolean;
var
  F: TMemIniFile;
  I: integer;
begin
  Result := false;
  if FolderKey(Filename, Folder) <> '' then
    Exit;
  AddSongPath(Folder, false);
  // a folder inside of another one is there already
  for I := 0 to SongPaths.Count - 1 do
    Result := Result or SameText(PlainPath(SongPaths[I] as IPath), PlainPath(Folder));
  if not Result then
    Exit;
  F := TMemIniFile.Create(Filename.ToNative);
  I := 1;
  while F.ReadString('Directories', 'SongDir' + IntToStr(I), '') <> '' do
    Inc(I);
  F.Free;
  SaveValue('Directories', 'SongDir' + IntToStr(I), Folder.ToNative);
end;

function TIni.OwnSongFolder(Index: integer): boolean;
begin
  Result := FolderKey(Filename, SongPaths[Index] as IPath) <> '';
end;

function TIni.RemoveSongFolder(Index: integer): boolean;
var
  F: TSafeIniFile;
  M: TMemIniFile;
  K: string;
begin
  K := FolderKey(Filename, SongPaths[Index] as IPath);
  Result := K <> '';
  if not Result then
    Exit;
  F := TSafeIniFile.Create(Filename.ToNative);
  try
    F.DeleteKey('Directories', K);
  finally
    F.Free;
  end;
  SongPaths.Delete(Index);
  // folders inside of it that are in the list as well are back
  M := TMemIniFile.Create(Filename.ToNative);
  LoadSongPaths(M);
  M.Free;
end;

// ---------------------------------------------------------------- rest

procedure TIni.UseLanguage;
begin
  ULanguage.Language.ChangeLanguage(ILanguage[Language]);
end;

function TIni.GetSensitivity: integer;
var
  I: integer;
begin
  // the nearest step, as a ratio
  Result := 1;
  for I := 2 to High(SENSITIVITY) do
    if Abs(Ln(SENSITIVITY[I] / MicThreshold)) < Abs(Ln(SENSITIVITY[Result] / MicThreshold)) then
      Result := I;
end;

procedure TIni.SetSensitivity(Step: integer);
begin
  MicThreshold := SENSITIVITY[EnsureRange(Step, Low(SENSITIVITY), High(SENSITIVITY))];
end;

procedure TIni.WindowResized(W, H: integer);
begin
  if FullScreen or ((W = WindowW) and (H = WindowH)) then
    Exit;
  WindowW := W;
  WindowH := H;
  fWindowChanged := true;
end;

procedure TIni.SaveWindow;
begin
  if fWindowChanged then
    SaveValue('Graphics', 'Resolution', BuildResolutionString(WindowW, WindowH));
end;

end.
