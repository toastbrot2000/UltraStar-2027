// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

unit USetups;

{*
 * Every combination of speakers, screen and microphones has its own delays.
 * The game remembers them and notices a combination it has not seen before.
 *}

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TSetup = record
    Sound, Screen, Mics: UTF8String;
    AVDelay, MicDelay: integer;
  end;

  TSetups = class
    private
      fList: array of TSetup;
      fLast: integer; // whose delays the game uses now, -1 = none
      function Find(const S: TSetup; AnyMics: boolean): integer;
      procedure Save(I: integer);
      procedure UseIt(I: integer);
    public
      Now: TSetup; // what is connected, names as the system calls them
      constructor Create;
      function IsNew: boolean; // looks what is connected and takes the delays of a known setup
      procedure Keep;          // the delays of the game belong to this setup from now on
      procedure Store(AVDelay, MicDelay: integer);
  end;

var
  Setups: TSetups;

function SoundOutput: UTF8String; // the device the sound comes out of
function ShortDeviceName(const Name: UTF8String): UTF8String;

implementation

uses
  sdl2,
  Classes,
  IniFiles,
  SysUtils,
  UGraphic,
  UIni,
  ULog,
  URecord;

const
  SECTION = 'Setup';

// "Mikrofon (2- USB Microphone)": the number changes with the socket
function ShortDeviceName(const Name: UTF8String): UTF8String;
var
  A, B: integer;
begin
  Result := Trim(Name);
  A := Pos('(', Result) + 1;
  B := A;
  while (B <= Length(Result)) and (Result[B] in ['0'..'9']) do
    Inc(B);
  if (A > 1) and (B > A) and (Copy(Result, B, 2) = '- ') then
    Delete(Result, A, B - A + 2);
end;

function SoundOutput: UTF8String;
var
  Name: PAnsiChar;
  Spec: TSDL_AudioSpec;
begin
  Result := SysUtils.GetEnvironmentVariable('USDX_TEST_SETUP');
  if Result <> '' then
    Exit;
  Name := nil;
  FillChar(Spec, SizeOf(Spec), 0);
  if (SDL_GetDefaultAudioInfo(@Name, @Spec, 0) = 0) and (Name <> nil) then
  begin
    Result := Trim(Name);
    SDL_free(Name);
  end;
end;

function ScreenName_: UTF8String;
var
  Index: integer;
  Name: PAnsiChar;
begin
  Result := '';
  Index := SDL_GetWindowDisplayIndex(Screen);
  if Index < 0 then
    Exit;
  Name := SDL_GetDisplayName(Index);
  if Name <> nil then
    Result := Trim(Name);
end;

// the connected ones that belong to a player
function MicNames: UTF8String;
var
  I, K: integer;
  Names: TStringList;
  Device: TAudioInputDevice;
  Used: boolean;
begin
  Names := TStringList.Create;
  try
    Names.Sorted := true;
    Names.Duplicates := dupIgnore;
    for I := 0 to High(AudioInputProcessor.DeviceList) do
    begin
      Device := AudioInputProcessor.DeviceList[I];
      if Device = nil then
        Continue;
      Used := false;
      with Ini.InputDeviceConfig[Device.CfgIndex] do
        for K := 0 to High(ChannelToPlayerMap) do
          Used := Used or (ChannelToPlayerMap[K] <> CHANNEL_OFF);
      if Used then
        Names.Add(ShortDeviceName(Device.Name));
    end;
    if (Names.Count = 0) and (SysUtils.GetEnvironmentVariable('USDX_TEST_SETUP') <> '') then
      Names.Add('Test microphone');
    Result := '';
    for I := 0 to Names.Count - 1 do
    begin
      if I > 0 then
        Result := Result + ', ';
      Result := Result + Names[I];
    end;
  finally
    Names.Free;
  end;
end;

constructor TSetups.Create;
var
  F: TMemIniFile;
  I: integer;
  S: string;
begin
  fLast := -1;
  F := TMemIniFile.Create(Ini.Filename.ToNative);
  try
    I := 1;
    while F.SectionExists(SECTION + IntToStr(I)) do
    begin
      S := SECTION + IntToStr(I);
      SetLength(fList, I);
      fList[I - 1].Sound := F.ReadString(S, 'Sound', '');
      fList[I - 1].Screen := F.ReadString(S, 'Screen', '');
      fList[I - 1].Mics := F.ReadString(S, 'Mics', '');
      fList[I - 1].AVDelay := F.ReadInteger(S, 'AVDelay', 0);
      fList[I - 1].MicDelay := F.ReadInteger(S, 'MicDelay', 140);
      Inc(I);
    end;
    fLast := F.ReadInteger('Setups', 'Last', 0) - 1;
    if fLast > High(fList) then
      fLast := -1;
  finally
    F.Free;
  end;
end;

function TSetups.Find(const S: TSetup; AnyMics: boolean): integer;
var
  I: integer;
begin
  Result := -1;
  for I := 0 to High(fList) do
    if SameText(fList[I].Sound, S.Sound) and SameText(fList[I].Screen, S.Screen) and (AnyMics or SameText(fList[I].Mics, S.Mics)) then
      Exit(I);
end;

procedure TSetups.Save(I: integer);
var
  S: string;
begin
  S := SECTION + IntToStr(I + 1);
  Ini.SaveValue(S, 'Sound', fList[I].Sound);
  Ini.SaveValue(S, 'Screen', fList[I].Screen);
  Ini.SaveValue(S, 'Mics', fList[I].Mics);
  Ini.SaveValue(S, 'AVDelay', IntToStr(fList[I].AVDelay));
  Ini.SaveValue(S, 'MicDelay', IntToStr(fList[I].MicDelay));
end;

procedure TSetups.UseIt(I: integer);
begin
  if I = fLast then
  begin
    // changed by hand in the options
    if (fList[I].AVDelay <> Ini.AVDelay) or (fList[I].MicDelay <> Ini.MicDelay) then
    begin
      fList[I].AVDelay := Ini.AVDelay;
      fList[I].MicDelay := Ini.MicDelay;
      Save(I);
    end;
    Exit;
  end;
  fLast := I;
  Ini.AVDelay := fList[I].AVDelay;
  Ini.MicDelay := fList[I].MicDelay;
  Ini.SaveValue('Game', 'AVDelay', IntToStr(Ini.AVDelay));
  Ini.SaveValue('Game', 'MicDelay', IntToStr(Ini.MicDelay));
  Ini.SaveValue('Setups', 'Last', IntToStr(I + 1));
  Log.LogStatus('Delays for ' + fList[I].Sound + ': ' + IntToStr(Ini.AVDelay) + ', ' + IntToStr(Ini.MicDelay), 'TSetups');
end;

function TSetups.IsNew: boolean;
var
  I: integer;
begin
  Result := false;
  Now.Sound := SoundOutput;
  Now.Screen := ScreenName_;
  Now.Mics := MicNames;
  if Now.Sound = '' then
    Exit;
  I := Find(Now, Now.Mics = '');
  if I >= 0 then
    UseIt(I)
  else
  begin
    fLast := -1; // changes by hand do not belong to the setup before
    Result := Now.Mics <> ''; // without a microphone there is nothing to measure
  end;
end;

procedure TSetups.Store(AVDelay, MicDelay: integer);
var
  I: integer;
begin
  I := Find(Now, false);
  if I < 0 then
  begin
    I := Length(fList);
    SetLength(fList, I + 1);
    fList[I] := Now;
  end;
  fList[I].AVDelay := AVDelay;
  fList[I].MicDelay := MicDelay;
  Save(I);
  fLast := -1;
  UseIt(I);
end;

procedure TSetups.Keep;
begin
  Store(Ini.AVDelay, Ini.MicDelay);
end;

end.
