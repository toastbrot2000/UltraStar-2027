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

{*
 * Game controllers. Every connected controller works, each one has a slot
 * (0 = first controller) that it gets back after a reconnect.
 *
 * Made to be forgiving with inexpensive controllers:
 *  - sticks need a clear push, so drift does not move the selection
 *  - a button that bounces counts as one press
 *  - the basic Bluetooth mode is used (no vibration, no light bar)
 *  - controllers unknown to SDL get the usual PS4 button order
 *
 * D-pad and both sticks are merged into four directions with hold-repeat.
 * Button presses go to PadHandler (see UMain), which asks the current screen
 * and otherwise sends the key from PadDefaultKey.
 *}
unit UJoystick;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  SDL2;

const
  cMaxPads = 8;

  // marks key events that were created by a controller button
  // (in TSDL_Keysym.unicode, which SDL does not use any more)
  cPadKeyMark = $50414431;

type
  // buttons by position, so they mean the same on every controller
  TPadButton = (
    pbSouth,    // PlayStation: cross     Xbox: A
    pbEast,     // PlayStation: circle    Xbox: B
    pbWest,     // PlayStation: square    Xbox: X
    pbNorth,    // PlayStation: triangle  Xbox: Y
    pbL1, pbR1, pbL2, pbR2,
    pbShare, pbOptions, pbGuide, pbL3, pbR3, pbTouchpad,
    pbUp, pbDown, pbLeft, pbRight
  );

  // what the player used last, decides which button hints are shown
  TInputDevice = (idKeyboard, idPlayStation, idXbox);

  TPadHandler = procedure(Pad: integer; Button: TPadButton; Repeated: boolean);

  TPadSource = (psButton, psLeftStick, psRightStick);

  TPad = record
    Handle: PSDL_GameController; // nil: slot is free
    Instance: TSDL_JoystickID;
    Serial: string;              // kept after a disconnect
    Name: string;
    Device: TInputDevice;
    Axes: array[0..5] of integer;
    Held: array[TPadButton] of set of TPadSource;
    ReleasedAt: array[TPadButton] of cardinal;
    NextRepeat: array[TPadButton] of cardinal;
    Repeats: array[TPadButton] of integer;
  end;

  TJoy = class
    private
      fPads: array[0..cMaxPads - 1] of TPad;
      function FindPad(Instance: TSDL_JoystickID): integer;
      function FreeSlot(const Serial: string): integer;
      procedure AddPad(DeviceIndex: integer);
      procedure RemovePad(Slot: integer);
      procedure SetSource(Slot: integer; Button: TPadButton; Source: TPadSource; Down: boolean);
      procedure SetStick(Slot: integer; Source: TPadSource; X, Y: integer);
      procedure Press(Slot: integer; Button: TPadButton; Repeated: boolean);
      function GetCount: integer;
    public
      constructor Create;
      destructor Destroy; override;

      // opens all controllers that are connected and not open yet
      procedure Rescan;
      procedure HandleEvent(const Event: TSDL_Event);
      // call once per frame, repeats held directions
      procedure Update;

      function IsConnected(Slot: integer): boolean;
      property Count: integer read GetCount;
  end;

var
  Joy: TJoy = nil;
  PadHandler: TPadHandler = nil;
  LastInputDevice: TInputDevice = idKeyboard;
  TestPads: integer = 0; // controllers that the test script pretends are there

procedure InitializeJoystick;
procedure FinalizeJoyStick;
function HasJoyStick: boolean;

procedure OnJoystickPollEvent(Event: TSDL_event);

// the key a button stands for if a screen has no own meaning for it, 0 if none
function PadDefaultKey(Button: TPadButton): TSDL_KeyCode;
// sends a key press to the current screen or popup
procedure PushPadKey(Key: TSDL_KeyCode; Repeated: boolean = false);

implementation

uses
  SysUtils,
  ULog;

const
  cSource = 'TJoy';

  cStickPress    = 18000; // of 32767
  cStickRelease  = 12000;
  cTriggerPress  = 14000;
  cTriggerRelease = 8000;

  cBounceTime    = 30;  // ms, a second press that soon after a release is a bounce
  cRepeatDelay   = 380; // ms until a held direction repeats
  cRepeatSlow    = 130; // ms between the first repeats
  cRepeatFast    = 45;  // ms after cRepeatSteps repeats
  cRepeatSteps   = 12;

  cDirections = [pbUp, pbDown, pbLeft, pbRight];
  cRepeating  = cDirections + [pbL1, pbR1];

  // button order most PS4 compatible controllers use if SDL does not know them
  cFallbackMapping = 'a:b1,b:b2,x:b0,y:b3,leftshoulder:b4,rightshoulder:b5,' +
    'lefttrigger:b6,righttrigger:b7,back:b8,start:b9,leftstick:b10,rightstick:b11,' +
    'guide:b12,touchpad:b13,dpup:h0.1,dpright:h0.2,dpdown:h0.4,dpleft:h0.8,' +
    'leftx:a0,lefty:a1,rightx:a2,righty:a5,';

  cNotMapped = pbGuide;

  // SDL_GameControllerType
  cTypeXbox360 = 1;
  cTypeXboxOne = 2;

// missing in the SDL 2.0.4 headers
function SDL_JoystickGetDeviceInstanceID(device_index: integer): TSDL_JoystickID; cdecl; external SDL_LibName;
function SDL_GameControllerGetType(gamecontroller: PSDL_GameController): integer; cdecl; external SDL_LibName;
function SDL_GameControllerGetSerial(gamecontroller: PSDL_GameController): PAnsiChar; cdecl; external SDL_LibName;

procedure InitializeJoystick;
begin
  if Assigned(Joy) then
    Exit;
  Log.LogStatus('Initialize Joystick', 'Initialization');
  Joy := TJoy.Create;
end;

procedure FinalizeJoyStick;
begin
  if Assigned(Joy) then
  begin
    Log.LogStatus('Uninitialize Joystick', 'Finalization');
    FreeAndNil(Joy);
    LastInputDevice := idKeyboard;
  end;
end;

function HasJoyStick: boolean;
begin
  Result := Assigned(Joy);
end;

procedure OnJoystickPollEvent(Event: TSDL_event);
begin
  if Assigned(Joy) then
    Joy.HandleEvent(Event);
end;

function PadDefaultKey(Button: TPadButton): TSDL_KeyCode;
begin
  case Button of
    pbSouth: Result := SDLK_RETURN;
    pbEast:  Result := SDLK_ESCAPE;
    pbL1:    Result := SDLK_PAGEUP;
    pbR1:    Result := SDLK_PAGEDOWN;
    pbUp:    Result := SDLK_UP;
    pbDown:  Result := SDLK_DOWN;
    pbLeft:  Result := SDLK_LEFT;
    pbRight: Result := SDLK_RIGHT;
    else     Result := 0;
  end;
end;

procedure PushPadKey(Key: TSDL_KeyCode; Repeated: boolean);
var
  Event: TSDL_Event;
begin
  Event := Default(TSDL_Event);
  Event.type_ := SDL_KEYDOWN;
  Event.key.state := 1;
  if Repeated then
    Event.key._repeat := 1;
  Event.key.keysym.sym := Key;
  Event.key.keysym.scancode := SDL_GetScancodeFromKey(Key);
  Event.key.keysym.unicode := cPadKeyMark;
  SDL_PushEvent(@Event);
end;

function ButtonFromSDL(Button: integer): TPadButton;
begin
  case Button of
    SDL_CONTROLLER_BUTTON_A:             Result := pbSouth;
    SDL_CONTROLLER_BUTTON_B:             Result := pbEast;
    SDL_CONTROLLER_BUTTON_X:             Result := pbWest;
    SDL_CONTROLLER_BUTTON_Y:             Result := pbNorth;
    SDL_CONTROLLER_BUTTON_BACK:          Result := pbShare;
    SDL_CONTROLLER_BUTTON_START:         Result := pbOptions;
    SDL_CONTROLLER_BUTTON_LEFTSTICK:     Result := pbL3;
    SDL_CONTROLLER_BUTTON_RIGHTSTICK:    Result := pbR3;
    SDL_CONTROLLER_BUTTON_LEFTSHOULDER:  Result := pbL1;
    SDL_CONTROLLER_BUTTON_RIGHTSHOULDER: Result := pbR1;
    SDL_CONTROLLER_BUTTON_DPAD_UP:       Result := pbUp;
    SDL_CONTROLLER_BUTTON_DPAD_DOWN:     Result := pbDown;
    SDL_CONTROLLER_BUTTON_DPAD_LEFT:     Result := pbLeft;
    SDL_CONTROLLER_BUTTON_DPAD_RIGHT:    Result := pbRight;
    20:                                  Result := pbTouchpad;
    else                                 Result := cNotMapped;
  end;
end;

{ TJoy }

constructor TJoy.Create;
begin
  inherited;
  // Vibration and light bar would need Sony's extended Bluetooth mode, which
  // inexpensive controllers often implement badly.
  SDL_SetHint('SDL_JOYSTICK_HIDAPI_PS4_RUMBLE', '0');
  SDL_SetHint('SDL_JOYSTICK_HIDAPI_PS5_RUMBLE', '0');
  if SDL_InitSubSystem(SDL_INIT_JOYSTICK or SDL_INIT_GAMECONTROLLER) <> 0 then
    Log.LogError('Controllers are not available: ' + SDL_GetError, cSource);
  Rescan;
  Log.LogStatus(Format('Controllers connected: %d', [Count]), cSource);
end;

destructor TJoy.Destroy;
var
  I: integer;
begin
  for I := 0 to High(fPads) do
    if Assigned(fPads[I].Handle) then
      SDL_GameControllerClose(fPads[I].Handle);
  SDL_QuitSubSystem(SDL_INIT_JOYSTICK or SDL_INIT_GAMECONTROLLER);
  inherited;
end;

function TJoy.FindPad(Instance: TSDL_JoystickID): integer;
begin
  for Result := 0 to High(fPads) do
    if Assigned(fPads[Result].Handle) and (fPads[Result].Instance = Instance) then
      Exit;
  Result := -1;
end;

// The slot the controller had before, else one nobody used, else any free one
function TJoy.FreeSlot(const Serial: string): integer;
begin
  if Serial <> '' then
    for Result := 0 to High(fPads) do
      if not Assigned(fPads[Result].Handle) and (fPads[Result].Serial = Serial) then
        Exit;
  // without a serial number the first free slot is the best guess
  for Result := 0 to High(fPads) do
    if not Assigned(fPads[Result].Handle) and ((Serial = '') or (fPads[Result].Serial = '')) then
      Exit;
  for Result := 0 to High(fPads) do
    if not Assigned(fPads[Result].Handle) then
      Exit;
  Result := -1;
end;

procedure TJoy.AddPad(DeviceIndex: integer);
var
  Joystick: PSDL_Joystick;
  Handle: PSDL_GameController;
  Guid: array[0..32] of AnsiChar;
  Slot, Buttons, Axes, Hats: integer;
  Serial, Name: string;
begin
  if SDL_IsGameController(DeviceIndex) <> SDL_TRUE then
  begin
    Joystick := SDL_JoystickOpen(DeviceIndex);
    if Joystick = nil then
      Exit;
    Buttons := SDL_JoystickNumButtons(Joystick);
    Axes := SDL_JoystickNumAxes(Joystick);
    Hats := SDL_JoystickNumHats(Joystick);
    Name := SDL_JoystickName(Joystick);
    SDL_JoystickGetGUIDString(SDL_JoystickGetGUID(Joystick), @Guid[0], SizeOf(Guid));
    SDL_JoystickClose(Joystick);
    Log.LogStatus(Format('Unknown controller "%s" %s: %d buttons, %d axes, %d hats',
      [Name, string(PAnsiChar(@Guid[0])), Buttons, Axes, Hats]), cSource);
    // leave other devices alone, e.g. headsets with media buttons
    if (Buttons < 10) or (Axes < 2) or (Hats < 1) then
      Exit;
    SDL_GameControllerAddMapping(PAnsiChar(AnsiString(string(PAnsiChar(@Guid[0])) +
      ',PS4 compatible controller,' + cFallbackMapping)));
  end;

  Handle := SDL_GameControllerOpen(DeviceIndex);
  if Handle = nil then
  begin
    Log.LogError(Format('Could not open controller %d: %s', [DeviceIndex, SDL_GetError]), cSource);
    Exit;
  end;

  Serial := SDL_GameControllerGetSerial(Handle);
  Slot := FreeSlot(Serial);
  if Slot < 0 then
  begin
    SDL_GameControllerClose(Handle);
    Exit;
  end;

  fPads[Slot] := Default(TPad);
  fPads[Slot].Handle := Handle;
  fPads[Slot].Instance := SDL_JoystickInstanceID(SDL_GameControllerGetJoystick(Handle));
  fPads[Slot].Serial := Serial;
  fPads[Slot].Name := SDL_GameControllerName(Handle);
  case SDL_GameControllerGetType(Handle) of
    cTypeXbox360, cTypeXboxOne: fPads[Slot].Device := idXbox;
    else                        fPads[Slot].Device := idPlayStation;
  end;
  Log.LogStatus(Format('Controller %d connected: %s', [Slot + 1, fPads[Slot].Name]), cSource);
end;

procedure TJoy.RemovePad(Slot: integer);
var
  Serial: string;
begin
  Log.LogStatus(Format('Controller %d disconnected: %s', [Slot + 1, fPads[Slot].Name]), cSource);
  SDL_GameControllerClose(fPads[Slot].Handle);
  // forget everything that was held, or it would repeat forever
  Serial := fPads[Slot].Serial;
  fPads[Slot] := Default(TPad);
  fPads[Slot].Serial := Serial;
end;

procedure TJoy.Rescan;
var
  I: integer;
begin
  for I := 0 to SDL_NumJoysticks - 1 do
    if FindPad(SDL_JoystickGetDeviceInstanceID(I)) < 0 then
      AddPad(I);
end;

procedure TJoy.Press(Slot: integer; Button: TPadButton; Repeated: boolean);
begin
  LastInputDevice := fPads[Slot].Device;
  if Assigned(PadHandler) then
    PadHandler(Slot, Button, Repeated);
end;

procedure TJoy.SetSource(Slot: integer; Button: TPadButton; Source: TPadSource; Down: boolean);
var
  WasHeld: boolean;
  Now: cardinal;
begin
  if Button = cNotMapped then
    Exit;

  Now := SDL_GetTicks;
  with fPads[Slot] do
  begin
    WasHeld := Held[Button] <> [];
    if Down then
      Include(Held[Button], Source)
    else
      Exclude(Held[Button], Source);

    if WasHeld and (Held[Button] = []) then
      ReleasedAt[Button] := Now
    else if not WasHeld and (Held[Button] <> []) then
    begin
      // a bounce continues the press before it
      if (ReleasedAt[Button] <> 0) and (Now - ReleasedAt[Button] < cBounceTime) then
        Exit;
      Repeats[Button] := 0;
      NextRepeat[Button] := Now + cRepeatDelay;
      Press(Slot, Button, false);
    end;
  end;
end;

// Only the stronger axis counts, so a slightly diagonal push stays straight
procedure TJoy.SetStick(Slot: integer; Source: TPadSource; X, Y: integer);

  procedure SetDirection(Button: TPadButton; Value, Other: integer);
  var
    Limit: integer;
  begin
    if Source in fPads[Slot].Held[Button] then
      Limit := cStickRelease
    else
      Limit := cStickPress;
    SetSource(Slot, Button, Source, (Value > Limit) and (Value >= Abs(Other)));
  end;

begin
  SetDirection(pbLeft, -X, Y);
  SetDirection(pbRight, X, Y);
  SetDirection(pbUp, -Y, X);
  SetDirection(pbDown, Y, X);
end;

procedure TJoy.HandleEvent(const Event: TSDL_Event);
var
  Slot: integer;

  procedure SetTrigger(Button: TPadButton; Value: integer);
  begin
    if fPads[Slot].Held[Button] <> [] then
      SetSource(Slot, Button, psButton, Value > cTriggerRelease)
    else
      SetSource(Slot, Button, psButton, Value > cTriggerPress);
  end;

begin
  case Event.type_ of
    // the index in the event can be outdated, so look at all devices
    SDL_JOYDEVICEADDED:
      Rescan;

    SDL_JOYDEVICEREMOVED:
      begin
        Slot := FindPad(Event.jdevice.which);
        if Slot >= 0 then
          RemovePad(Slot);
      end;

    SDL_CONTROLLERBUTTONDOWN, SDL_CONTROLLERBUTTONUP:
      begin
        Slot := FindPad(Event.cbutton.which);
        if Slot >= 0 then
          SetSource(Slot, ButtonFromSDL(Event.cbutton.button), psButton, Event.type_ = SDL_CONTROLLERBUTTONDOWN);
      end;

    SDL_CONTROLLERAXISMOTION:
      begin
        Slot := FindPad(Event.caxis.which);
        if (Slot < 0) or (Event.caxis.axis > High(fPads[Slot].Axes)) then
          Exit;
        with fPads[Slot] do
        begin
          Axes[Event.caxis.axis] := Event.caxis.value;
          case Event.caxis.axis of
            SDL_CONTROLLER_AXIS_LEFTX, SDL_CONTROLLER_AXIS_LEFTY:
              SetStick(Slot, psLeftStick, Axes[SDL_CONTROLLER_AXIS_LEFTX], Axes[SDL_CONTROLLER_AXIS_LEFTY]);
            SDL_CONTROLLER_AXIS_RIGHTX, SDL_CONTROLLER_AXIS_RIGHTY:
              SetStick(Slot, psRightStick, Axes[SDL_CONTROLLER_AXIS_RIGHTX], Axes[SDL_CONTROLLER_AXIS_RIGHTY]);
            SDL_CONTROLLER_AXIS_TRIGGERLEFT:
              SetTrigger(pbL2, Event.caxis.value);
            SDL_CONTROLLER_AXIS_TRIGGERRIGHT:
              SetTrigger(pbR2, Event.caxis.value);
          end;
        end;
      end;
  end;
end;

procedure TJoy.Update;
var
  Slot, Step: integer;
  Button: TPadButton;
  Now: cardinal;
begin
  Now := SDL_GetTicks;
  for Slot := 0 to High(fPads) do
    if Assigned(fPads[Slot].Handle) then
      for Button := Low(TPadButton) to High(TPadButton) do
        with fPads[Slot] do
          if (Button in cRepeating) and (Held[Button] <> []) and (Now >= NextRepeat[Button]) then
          begin
            Step := Repeats[Button];
            if Step > cRepeatSteps then
              Step := cRepeatSteps;
            Inc(Repeats[Button]);
            // from now, not from the planned time: no burst after a slow frame
            NextRepeat[Button] := Now + cardinal(cRepeatSlow - (cRepeatSlow - cRepeatFast) * Step div cRepeatSteps);
            Press(Slot, Button, true);
          end;
end;

function TJoy.IsConnected(Slot: integer): boolean;
begin
  Result := (Slot >= 0) and (Slot <= High(fPads)) and (Assigned(fPads[Slot].Handle) or (Slot < TestPads));
end;

function TJoy.GetCount: integer;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to High(fPads) do
    if Assigned(fPads[I].Handle) or (I < TestPads) then
      Inc(Result);
end;

end.
