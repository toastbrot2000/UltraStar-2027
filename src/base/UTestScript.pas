// Part of an unofficial fork of UltraStar Deluxe, written in December 2026 by
// Claude (Anthropic's AI) under the direction of the fork's owner, see docs/CHANGES.md.
// GPL-2.0-or-later, WITHOUT ANY WARRANTY, see LICENSE.

{* UltraStar Deluxe - Karaoke Game
 *
 * Developer tool: plays back scripted input and saves screenshots, so screens
 * can be checked without a person at the keyboard.
 *
 *   ultrastardx -testscript <file>
 *
 * One command per line, empty lines and lines starting with # are ignored:
 *   wait <ms>               wait
 *   key <SDL key name>      press and release a key, e.g. "key Return"
 *   pad [n] [xbox] <button> press a button of controller n (1 if left out): south, east,
 *                           west, north, up, down, left, right, l1, r1, l2, r2, share, options
 *   pads <n>                pretend that n controllers are connected
 *   text <text>             type text
 *   goto main|song|name|options
 *   select <Artist> : <Title>   select a song in the song screen
 *   screen <name>           wait up to 20 s until this screen class is shown
 *   shot <file.bmp>         save the next frame
 *   fps <ms>                measure frame times and write them to the log
 *   unplug <n>, plug <n>    pull out a test microphone ("mics", from 1) and put it back
 *   log <text>
 *   quit                    (also happens at the end of the script)
 *}
unit UTestScript;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

// Call once per frame after drawing and before swapping buffers.
// Returns false if the game should quit.
function TestScriptTick: boolean;

implementation

uses
  Classes,
  Math,
  SysUtils,
  TypInfo,
  sdl2,
  UCommandLine,
  UDisplay,
  UGraphic,
  UImage,
  UJoystick,
  ULog,
  UMenu,
  UMusic,
  UNote,
  UParty,
  UPath,
  URecord,
  URenderer,
  USongs;

const
  cSource = 'TestScript';
  cScreenTimeout = 20000;

var
  Lines: TStringList = nil;
  Line: integer = 0;
  WaitUntil: cardinal = 0;
  ScreenDeadline: cardinal = 0;
  FpsEnd, FpsLast, FpsMax, FpsSum: cardinal;
  FpsFrames, FpsSlow: integer;
  FpsRunning: boolean = false;

type
  // hears a steady tone, the second channel is quiet
  TFakeMic = class(TAudioInputDevice)
    public
      Running, Unplugged: boolean;
      function Start: boolean; override;
      function Stop: boolean; override;
      function Lost: boolean; override;
      function Reopen: boolean; override;
  end;

function TFakeMic.Start: boolean;
var
  I: integer;
begin
  Running := true;
  if Assigned(CaptureChannel[0]) then
    for I := 0 to High(CaptureChannel[0].AnalysisBuffer) do
      CaptureChannel[0].AnalysisBuffer[I] := Round(9000 * Sin(I / 12));
  Result := true;
end;

function TFakeMic.Stop: boolean;
begin
  Running := false;
  Result := true;
end;

function TFakeMic.Lost: boolean;
begin
  Result := Running and Unplugged;
end;

function TFakeMic.Reopen: boolean;
begin
  Result := not Unplugged and Start;
end;

procedure PlugMic(const Arg: string; Out_: boolean);
var
  I: integer;
begin
  I := StrToIntDef(Arg, 0) - 1;
  if (I >= 0) and (I <= High(AudioInputProcessor.DeviceList)) and (AudioInputProcessor.DeviceList[I] is TFakeMic) then
    TFakeMic(AudioInputProcessor.DeviceList[I]).Unplugged := Out_;
end;

// "One|Two*2" = one microphone and an adapter with two
procedure FakeMics(const Arg: string);
var
  Names: TStringList;
  I, Channels: integer;
  Mic: TFakeMic;
begin
  AudioInput.CaptureStop;
  Names := TStringList.Create;
  Names.StrictDelimiter := true;
  Names.Delimiter := '|';
  Names.DelimitedText := Arg;
  AudioInputProcessor.Fake := true;
  SetLength(AudioInputProcessor.DeviceList, Names.Count);
  for I := 0 to Names.Count - 1 do
  begin
    Channels := 1;
    if Pos('*2', Names[I]) > 0 then
      Channels := 2;
    Mic := TFakeMic.Create;
    Mic.Name := StringReplace(Names[I], '*2', '', []);
    Mic.AudioFormat := TAudioFormatInfo.Create(Channels, 44100, asfS16);
    SetLength(Mic.CaptureChannel, Channels);
    AudioInputProcessor.DeviceList[I] := Mic;
  end;
  Names.Free;
  AudioInputProcessor.UpdateInputDeviceConfig;
end;

procedure PushKey(const Name: string);
var
  Event: TSDL_Event;
  Key: TSDL_KeyCode;
begin
  Key := SDL_GetKeyFromName(PAnsiChar(AnsiString(Name)));
  if Key = 0 then
  begin
    Log.LogError('Unknown key: ' + Name, cSource);
    Exit;
  end;
  Event := Default(TSDL_Event);
  Event.type_ := SDL_KEYDOWN;
  Event.key.keysym.sym := Key;
  Event.key.keysym.scancode := SDL_GetScancodeFromKey(Key);
  SDL_PushEvent(@Event);
  Event.type_ := SDL_KEYUP;
  SDL_PushEvent(@Event);
end;

// a button of a controller that is not there
procedure PushButton(Name: string);
var
  B: TPadButton;
  Pad: integer;
begin
  // "pad 2 south": the second controller
  Pad := 0;
  if (Name <> '') and (Name[1] in ['1'..'8']) and (Pos(' ', Name) = 2) then
  begin
    Pad := Ord(Name[1]) - Ord('1');
    Delete(Name, 1, 2);
  end;
  LastInputDevice := idPlayStation;
  if Pos('xbox ', Name) = 1 then
    LastInputDevice := idXbox;
  for B := Low(B) to High(B) do
    if CompareText(GetEnumName(TypeInfo(TPadButton), Ord(B)), 'pb' + Copy(Name, LastDelimiter(' ', Name) + 1, 20)) = 0 then
    begin
      PadHandler(Pad, B, false);
      Exit;
    end;
  Log.LogError('Unknown button: ' + Name, cSource);
end;

procedure PushText(const Text: UTF8String);
var
  Event: TSDL_Event;
  I, Len: integer;
begin
  I := 1;
  while I <= Length(Text) do
  begin
    case Ord(Text[I]) of
      $C0..$DF: Len := 2;
      $E0..$EF: Len := 3;
      $F0..$F7: Len := 4;
      else      Len := 1;
    end;
    Event := Default(TSDL_Event);
    Event.type_ := SDL_TEXTINPUT;
    Move(Text[I], Event.text.text[0], Min(Len, Length(Text) - I + 1));
    SDL_PushEvent(@Event);
    Inc(I, Len);
  end;
end;

procedure SaveFrame(const Name: string);
var
  Data: PByte;
  Surface: PSDL_Surface;
  RowSize: integer;
begin
  Data := Renderer.GetFrameBufferData(RowSize);
  Surface := SDL_CreateRGBSurfaceFrom(Data, ScreenW, ScreenH, 24, RowSize, $0000FF, $00FF00, $FF0000, 0);
  if WriteBMPImage(Path(Name), Surface) then
    Log.LogStatus('Saved ' + Name, cSource)
  else
    Log.LogError('Could not save ' + Name, cSource);
  SDL_FreeSurface(Surface);
  FreeMem(Data);
end;

procedure GotoScreen(const Name: string);
var
  Target: PMenu;
begin
  if Name = 'main' then Target := @ScreenMain
  else if Name = 'song' then Target := @ScreenSongs
  else if Name = 'party' then Target := @ScreenParty
  else if Name = 'stats' then Target := @ScreenStatMain
  else if Name = 'options' then Target := @ScreenSettings
  else
  begin
    Log.LogError('Unknown screen: ' + Name, cSource);
    Exit;
  end;
  Display.FadeTo(Target);
end;

procedure SelectSong(const ArtistTitle: UTF8String);
var
  I: integer;
begin
  for I := 0 to High(CatSongs.Song) do
    if SameText(CatSongs.Song[I].Artist + ' : ' + CatSongs.Song[I].Title, ArtistTitle) then
    begin
      ScreenSongs.Show(CatSongs.Song[I]);
      Exit;
    end;
  Log.LogError('Song not found: ' + ArtistTitle, cSource);
end;

function CurrentScreenName: string;
begin
  Result := '';
  if Assigned(Display.CurrentScreen) and Assigned(Display.CurrentScreen^) and not Assigned(Display.NextScreen) then
    Result := Display.CurrentScreen^.ClassName;
end;

procedure UpdateFps(Now: cardinal);
var
  Delta: cardinal;
begin
  if FpsFrames >= 0 then
  begin
    Delta := Now - FpsLast;
    Inc(FpsSum, Delta);
    FpsMax := Max(FpsMax, Delta);
    if Delta > 20 then
      Inc(FpsSlow);
  end;
  Inc(FpsFrames);
  FpsLast := Now;
  if (Now >= FpsEnd) and (FpsFrames > 0) then
  begin
    FpsRunning := false;
    Log.LogStatus(Format('fps: frames=%d average=%.1fms longest=%dms over20ms=%d',
      [FpsFrames, FpsSum / FpsFrames, FpsMax, FpsSlow]), cSource);
  end;
end;

function TestScriptTick: boolean;
var
  Now: cardinal;
  Command, Arg: string;
  P: integer;
begin
  Result := true;
  if Params.TestScript.IsUnset then
    Exit;

  Now := SDL_GetTicks;
  if Lines = nil then
  begin
    Lines := TStringList.Create;
    Lines.LoadFromFile(Params.TestScript.ToNative);
  end;

  if FpsRunning then
  begin
    UpdateFps(Now);
    Exit;
  end;

  while true do
  begin
    if Now < WaitUntil then
      Exit;
    if Line >= Lines.Count then
      Exit(false);

    Command := Trim(Lines[Line]);
    P := Pos(' ', Command);
    if P > 0 then
    begin
      Arg := Trim(Copy(Command, P + 1, Length(Command)));
      Command := Copy(Command, 1, P - 1);
    end
    else
      Arg := '';

    // "screen Name" or "screen Name 150000" to wait longer
    if Command = 'screen' then
    begin
      P := Pos(' ', Arg);
      if ScreenDeadline = 0 then
        ScreenDeadline := Now + cardinal(IfThen(P > 0, StrToIntDef(Copy(Arg, P + 1, 9), 0), cScreenTimeout));
      if P > 0 then
        Arg := Copy(Arg, 1, P - 1);
      if not SameText(CurrentScreenName, Arg) then
      begin
        if Now < ScreenDeadline then
          Exit;
        Log.LogError(Format('Expected screen %s, but got %s', [Arg, CurrentScreenName]), cSource);
      end;
      ScreenDeadline := 0;
    end;

    Inc(Line);
    if (Command = '') or (Command[1] = '#') or (Command = 'screen') then
      Continue;

    if Command = 'wait' then
      WaitUntil := Now + cardinal(StrToIntDef(Arg, 0))
    else if Command = 'key' then
    begin
      PushKey(Arg);
      Exit; // let the game handle it before the next command
    end
    else if Command = 'pads' then
      TestPads := StrToIntDef(Arg, 0)
    else if Command = 'pad' then
    begin
      PushButton(Arg);
      Exit;
    end
    else if Command = 'text' then
    begin
      PushText(Arg);
      Exit;
    end
    else if Command = 'shot' then
      SaveFrame(Arg)
    else if Command = 'goto' then
    begin
      GotoScreen(Arg);
      Exit;
    end
    else if Command = 'select' then
    begin
      SelectSong(Arg);
      Exit;
    end
    else if Command = 'fps' then
    begin
      FpsRunning := true;
      FpsEnd := Now + cardinal(StrToIntDef(Arg, 1000));
      FpsFrames := -1;
      FpsSum := 0;
      FpsMax := 0;
      FpsSlow := 0;
      Exit;
    end
    else if Command = 'sing' then
      TestSinging := Arg <> 'off'
    else if Command = 'mics' then
      FakeMics(Arg)
    else if Command = 'unplug' then
      PlugMic(Arg, true)
    else if Command = 'plug' then
      PlugMic(Arg, false)
    else if Command = 'kind' then
      Party.Rules.Forced := StrToIntDef(Arg, -1)
    else if Command = 'twist' then
      Party.Rules.ForcedTwist := StrToIntDef(Arg, -1)
    else if Command = 'event' then
      Party.Rules.ForcedEvent := StrToIntDef(Arg, -1)
    else if Command = 'log' then
      Log.LogStatus(Arg, cSource)
    else if Command = 'quit' then
      Exit(false)
    else
      Log.LogError('Unknown command: ' + Command, cSource);
  end;
end;

finalization
  FreeAndNil(Lines);

end.
