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
 *
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UMain.pas $
 * $Id: UMain.pas 2631 2010-09-05 15:26:08Z tobigun $
 *}

unit UMain;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  SysUtils,
  SDL2;

var
  CheckMouseButton: boolean; // for checking mouse motion
  MAX_FPS: Byte; // 0 to 255 is enough


procedure Main;
procedure MainLoop;
procedure CheckEvents;
procedure StartTextInput;
procedure StopTextInput;
procedure SetTextInput(enabled: boolean);

type
  TMainThreadExecProc = procedure(Data: Pointer);

const
  MAINTHREAD_EXEC_EVENT = SDL_USEREVENT + 2;

{*
 * Delegates execution of procedure Proc to the main thread.
 * The Data pointer is passed to the procedure when it is called.
 * The main thread is notified by signaling a MAINTHREAD_EXEC_EVENT which
 * is handled in CheckEvents.
 * Note that Data must not be a pointer to local data. If you want to pass local
 * data, use Getmem() or New() or create a temporary object.
 *}
procedure MainThreadExec(Proc: TMainThreadExecProc; Data: Pointer);

function PopupVisible: boolean; // a message covers the screen

implementation

uses
  UAccessibility,
  UCountIn,
  USetups,
  UCompanion,
  UPhone,
  UUpdate,
  math,
  UCommandLine,
  UCommon,
  UConfig,
  UDataBase,
  UDisplay,
  UGraphic,
  UIni,
  UJoystick,
  ULanguage,
  ULog,
  UPathUtils,
  UPlaylist,
  UPopup,
  UMusic,
  URecord,
  UBeatTimer,
  UPlatform,
  URenderer,
  UScreenSingController,
  USongs,
  UTestScript,
  UParty,
  UTime,
  UProfiles,
  USongArt;

// starts singing the song given with the -song parameter
procedure StartSingleSong;
begin
  if (Songs.SongList.Count = 0) then
  begin
    Log.LogError('Could not load song: ' + Params.Song.ToNative, 'StartSingleSong');
    ExitCode := 1;
    Display.Quit;
    Exit;
  end;

  CatSongs.Selected := 0;

  ApplySingers;
  Display.CurrentScreen^.FadeTo(@ScreenSing);
end;

// True if one of the global popups covers the current screen
function PopupVisible: boolean;
begin
  Result := Assigned(Popup) and Popup.Visible;
end;

// A controller button was pressed: the current screen decides first, then the
// button acts like its default key
procedure HandlePadButton(Pad: integer; Button: TPadButton; Repeated: boolean);
var
  Key: TSDL_KeyCode;
begin
  // drop input when changing screens
  if Assigned(Display.NextScreen) or not Assigned(Display.CurrentScreen) then
    Exit;
  if not PopupVisible and Display.CurrentScreen^.ParseController(Pad, Button, Repeated) then
    Exit;
  Key := PadDefaultKey(Button);
  if Key <> 0 then
    PushPadKey(Key, Repeated);
end;

procedure Main;
var
  WindowTitle: string;
begin
  {$IFNDEF Debug}
  try
  {$ENDIF}
    SetMultiByteConversionCodePage(CP_UTF8);
    {$IFDEF FPC}
    SetMultiByteFileSystemCodePage(CP_UTF8);
    SetMultiByteRTLFileSystemCodePage(CP_UTF8);
    {$ENDIF}
    Randomize; // another video behind the menu at every start
    WindowTitle := USDXVersionStr;

    Platform.Init;
    Log.Title := WindowTitle;
    Log.FileOutputEnabled := true;
    
    // Commandline Parameter Parser
    Params := TCMDParams.Create;

    // test scripts run unseen beside a game in use
    if (SysUtils.GetEnvironmentVariable('USDX_HIDDEN') = '') and Platform.TerminateIfAlreadyRunning(WindowTitle) then
      Exit;

    // fix floating-point exceptions (FPE)
    DisableFloatingPointExceptions();
    // fix the locale for string-to-float parsing in C-libs
    SetDefaultNumericLocale();

    // setup separators for parsing
    // Note: ThousandSeparator must be set because of a bug in TIniFile.ReadFloat
    DefaultFormatSettings.ThousandSeparator := ',';
    DefaultFormatSettings.DecimalSeparator := '.';

    //------------------------------
    // StartUp - create classes and load files
    //------------------------------

    // initialize SDL
    // without SDL_INIT_TIMER SDL_GetTicks() might return strange values
    SDL_SetHint(SDL_HINT_WINDOWS_DISABLE_THREAD_NAMING, '1');
    SDL_Init(SDL_INIT_VIDEO or SDL_INIT_TIMER);
    //SDL_EnableUnicode(1);  //not necessary in SDL2 any more



    USTime := TTime.Create;

    // Language
    Log.LogStatus('Initialize Paths', 'Initialization');
    InitializePaths;
    Log.SetLogFileLevel(50);
    Log.LogStatus('Load Language', 'Initialization');
    Language := TLanguage.Create;

    // add const values:
    Language.AddConst('US_VERSION', USDXVersionStr);

    Log.LogStatus('DataBase System', 'Initialization');
    DataBase := TDataBaseSystem.Create;

    DataBase.Init(Platform.GetGameUserPath.Append('Ultrastar.db'));

    // Ini + Paths
    Log.LogStatus('Load Ini', 'Initialization');
    Ini := TIni.Create;
    Ini.Load;
    if DataBase.Damaged <> '' then
      ShowMessage(Format(Language.Translate('SCORES_DAMAGED'), [DataBase.Damaged]));

    AccStart;

    // the first run
    if not Ini.Filename.IsFile then
      Ini.Save;

    // Sound
    InitializeSound();

    // Lyrics-engine with media reference timer
    LyricsState := TLyricsState.Create();

    Profiles := TProfiles.Create;
    RestoreSingers;

    // Graphics
    Initialize3D(WindowTitle);

    // Playlist Manager
    Log.LogStatus('Playlist Manager', 'Initialization');
    PlaylistMan := TPlaylistManager.Create;

    PadHandler := HandlePadButton;
    // test scripts must also work while another window is in front
    if not Params.TestScript.IsUnset then
      SDL_SetHint('SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS', '1');
    InitializeJoystick;
    
    Setups := TSetups.Create;
    Companion := TCompanion.Create;
    Phone := TPhone.Create;
    Update := TUpdate.Create;

    Party := TParty.Create;
    ApplySingers;
    ScreenSing := TScreenSingController.Create;

    if Params.Song.IsSet then
      StartSingleSong;

    //------------------------------
    // Start Mainloop
    //------------------------------
    Log.LogStatus('Main Loop', 'Initialization');
    MainLoop;

  {$IFNDEF Debug}
  finally
  {$ENDIF}
    //------------------------------
    // Finish Application
    //------------------------------

    // TODO:
    // call an uninitialize routine for every initialize step
    // or at least use the corresponding Free methods

    Log.LogStatus('Closing DB file', 'Finalization');
    if (DataBase <> nil) then
    begin
         DataBase.Destroy();
    end;

    if Assigned(Ini) then
      Ini.SaveWindow;
    AccStop;
    CountInFree;
    Log.LogStatus('Finalize Media', 'Finalization');
    FinalizeMedia();

    FinalizeJoyStick;

    // before the graphics, they hold textures
    SongArtFree;
    FreeAndNil(Phone);
    FreeAndNil(Companion);
    FreeAndNil(Profiles);

    Log.LogStatus('Uninitialize 3D', 'Finalization');
    FreeAndNil(Setups);
    Finalize3D();

    Log.LogStatus('Finalize SDL', 'Finalization');
    SDL_Quit();
    FreeAndNil(Update); // may start the installer, so it is the last one

    Log.LogStatus('Finalize Log', 'Finalization');
  {$IFNDEF Debug}
  end;
  {$ENDIF}
end;

procedure StartTextInput;
begin
  SDL_StartTextInput;
end;

procedure StopTextInput;
begin
  SDL_StopTextInput;
end;

procedure SetTextInput(enabled: boolean);
begin
  if enabled then StartTextInput else StopTextInput;
end;

// True if waiting for the screen refresh already keeps the game at or below
// MaxFPS. Sleeping on top of that makes the game miss refreshes: a sleep often
// ends a little late, and each time that costs a whole frame.
function VSyncLimitsFrames(MaxFPS: integer): boolean;
var
  Mode: TSDL_DisplayMode;
begin
  Result := Renderer.VSync and
            (SDL_GetCurrentDisplayMode(Max(0, SDL_GetWindowDisplayIndex(Screen)), @Mode) = 0) and
            (Mode.refresh_rate > 0) and (Mode.refresh_rate <= MaxFPS + 1);
end;

procedure MainLoop;
const
  cUnsyncedFrames = 30;
var
  FastFrames:       integer;
  Delay:            integer;
  TicksCurrent:     cardinal;
  TicksBeforeFrame: cardinal;
  Done:             boolean;
  Report: string;
  I,J: Integer;
  BackTraceFunction: TBacktraceStrFunc;
begin
  Max_FPS := Ini.MaxFramerate;
  // need to explicitly stop this because it appears to be started by default
  SDL_StopTextInput;
  Done := false;
  J := 1;
  CountSkipTime();
  FastFrames := 0;
  repeat
    try
    begin
      TicksBeforeFrame := SDL_GetTicks;

      // keyboard/mouse/joystick events
      CheckEvents;

      // reopen the audio output if the system took it away
      AudioPlayback.CheckOutputDevice;

      // reload the songs if requested (F5)
      ReloadSongsIfRequested;
      Companion.Tick;
      Phone.Tick;
      Update.Tick;

      // display
      Done := not Display.Draw;
      AccTick;
      if not TestScriptTick then
        Done := true;
      Renderer.SwapBuffers;

      // FPS limiter
      TicksCurrent := SDL_GetTicks;
      Delay := 1000 div MAX_FPS - (TicksCurrent - TicksBeforeFrame);

      // the swap returns at once if the driver ignores vsync or the window is
      // minimized; only then the limiter is needed in addition to vsync
      if Delay > 500 div MAX_FPS then
        Inc(FastFrames)
      else
        FastFrames := 0;

      if (Delay >= 1) and ((FastFrames >= cUnsyncedFrames) or not VSyncLimitsFrames(MAX_FPS)) then
        SDL_Delay(Delay);

      CountSkipTime;
      J:=1;
    end
    except
      on E : Exception do
      begin
        J := J+1;
        if J > 1 then
        begin
          Report := 'Sorry, an error ocurred! Please report this error to the game-developers. Also check the Error.log file in the game folder.' + LineEnding +
            'Stacktrace:' + LineEnding;
          if E <> nil then begin
            Report := Report + 'Exception class: ' + E.ClassName + LineEnding +
            'Message: ' + E.Message + LineEnding;
          end;
          BackTraceFunction := Platform.GetBackTraceFunction();
          Report := Report + BackTraceFunction(ExceptAddr);
          for I := 0 to ExceptFrameCount - 1 do
            Report := Report + LineEnding + BackTraceFunction(ExceptFrames[I]);
          Log.LogError(Report, 'MainLoop');
          if Params.TestScript.IsUnset then
            ShowMessage(Report);
          done := true;
        end
        else
        begin
          done := false;
        end;
      end;
    end;
  until Done;

end;

// F11 and Alt+Enter
procedure ToggleFullScreen;
begin
  SwitchFullScreen(not Ini.FullScreen);
  Ini.Save;
end;

procedure CheckEvents;
var
  Event:     TSDL_event;
  KeyCharUnicode: UCS4Char;
  SimKey: LongWord;
  mouseDown: boolean;
  mouseBtn:  integer;
  mouseX, mouseY: PInt;
  SuppressKey: boolean;
  UpdateMouse: boolean;
begin
  SuppressKey := false;
  while (SDL_PollEvent(@Event) <> 0) do
  begin
    case Event.type_ of
      SDL_QUITEV:
      begin
        Display.Quit;
      end;

      SDL_MOUSEMOTION, SDL_MOUSEBUTTONDOWN, SDL_MOUSEBUTTONUP, SDL_MOUSEWHEEL:
      begin
        begin
          UpdateMouse := true;
          case Event.type_ of
            SDL_MOUSEBUTTONDOWN:
            begin
              mouseDown := true;
              mouseBtn  := Event.button.button;
              CheckMouseButton := true;
            end;
            SDL_MOUSEBUTTONUP:
            begin
              mouseDown := false;
              mouseBtn  := Event.button.button;
              CheckMouseButton := false;
            end;
            SDL_MOUSEMOTION:
            begin
              if (CheckMouseButton) then
                mouseDown := true
              else
                mouseDown := false;
              mouseBtn  := 0;
            end;
            SDL_MOUSEWHEEL:
            begin
              UpdateMouse := false;
              mouseDown   := (Event.wheel.y <> 0);
              mouseBtn    := SDL_BUTTON_WHEELDOWN;
              if (Event.wheel.y > 0) then mouseBtn := SDL_BUTTON_WHEELUP;

              // some menu buttons require proper mouse location for trying to
              // react to mouse wheel navigation simulation (see UMenu.ParseMouse)
              SDL_GetMouseState(@mouseX, @mouseY);
              Event.button.x := longint(mouseX);
              Event.button.y := longint(mouseY);
            end;
          end;

          if UpdateMouse then
            Display.MouseMoved;

          if not Assigned(Display.NextScreen) then
          begin //drop input when changing screens
            if PopupVisible then
              Popup.ParseMouse(mouseDown)
            else
              Display.ParseMouse(mouseBtn, mouseDown, Event.button.x, Event.button.y);
          end;
        end;
      end;
      SDL_WINDOWEVENT://SDL_WINDOWEVENT_RESIZED:
      begin
        case Event.window.event of
          SDL_WINDOWEVENT_RESIZED: OnWindowResized(Event.window.data1, Event.window.data2);
        end
      end;
      SDL_KEYDOWN, SDL_TEXTINPUT:
        begin
          if (Event.type_ = SDL_KEYDOWN) and (Event.key.keysym.unicode <> cPadKeyMark) then
            LastInputDevice := idKeyboard;

          // translate CTRL-A (ASCII 1) - CTRL-Z (ASCII 26) to correct charcodes.
          // keysyms (SDLK_A, ...) could be used instead but they ignore the
          // current key mapping (if 'a' is pressed on a French keyboard the
          // .unicode field will be 'a' and .sym SDLK_Q).
          // IMPORTANT: if CTRL is pressed with a key different than 'A'-'Z' SDL
          // will set .unicode to 0. There is no possibility to obtain a
          // translated charcode. Use keysyms instead.
          //if (Event.key.keysym.unicode in [1 .. 26]) then
          //  Event.key.keysym.unicode := Ord('A') + Event.key.keysym.unicode - 1;

          if Event.key.keysym.sym = SDLK_RETURN then
          begin
            if (SDL_GetModState and (KMOD_LSHIFT + KMOD_RSHIFT + KMOD_LCTRL + KMOD_RCTRL + KMOD_LALT  + KMOD_RALT) = KMOD_LALT) then
            begin
              ToggleFullScreen;
              Break;
            end;
          end;

          // remap the "keypad enter" key to the "standard enter" key
          if (Event.key.keysym.sym = SDLK_KP_ENTER) then Event.key.keysym.sym := SDLK_RETURN;

          // ignore auto-repeat of confirm/back keys: a held (or, on some Wayland
          // compositors, falsely repeated) Enter/Escape must not trigger the next screen
          if (Event.type_ = SDL_KEYDOWN) and (Event.key._repeat <> 0) and
             ((Event.key.keysym.sym = SDLK_RETURN) or (Event.key.keysym.sym = SDLK_ESCAPE)) then
            Continue;

          if not Assigned(Display.NextScreen) then
          begin //drop input when changing screens
            KeyCharUnicode:=0;
            if (Event.type_ = SDL_TEXTINPUT) and (Event.text.text <> '') then
            try
              KeyCharUnicode:=UnicodeStringToUCS4String(UnicodeString(UTF8String(Event.text.text)))[0];
              //KeyCharUnicode:=UnicodeStringToUCS4String(UnicodeString(Event.key.keysym.unicode))[1];//Event.text.text)[0];
            except
            end;

            SimKey :=0;
            if((Event.key.keysym.sym > Low(LongWord)) and (Event.key.keysym.sym < High(LongWord))) then
            begin
              SimKey := Event.key.keysym.sym;
            end;

            // if print is pressed -> make screenshot and save to screenshot path
            if (SimKey = SDLK_SYSREQ) or (SimKey = SDLK_PRINTSCREEN) then
              Display.HandleSDLScreenshotKey(SimKey, Event.key.keysym._mod)
            // reads the screen aloud
            else if AccKey(SimKey) then
              // done
            // a message is over the screen
            else if PopupVisible then
              Popup.ParseInput(SimKey)
            else if (Display.ShouldHandleInput(LongWord(SimKey), KeyCharUnicode, true, SuppressKey)) then
              Display.ParseInput(SimKey, KeyCharUnicode, true);

            if (not SuppressKey and (Event.key.keysym.sym = SDLK_F11)) then // toggle full screen
            begin
              ToggleFullScreen;
            end;
          end;
        end;
      SDL_CONTROLLERDEVICEADDED, SDL_CONTROLLERDEVICEREMOVED,
      SDL_CONTROLLERBUTTONDOWN, SDL_CONTROLLERBUTTONUP, SDL_CONTROLLERAXISMOTION,
      SDL_JOYAXISMOTION, SDL_JOYBALLMOTION, SDL_JOYBUTTONDOWN, SDL_JOYBUTTONUP,
      SDL_JOYDEVICEADDED, SDL_JOYDEVICEREMOVED, SDL_JOYHATMOTION:
        begin
          OnJoystickPollEvent(Event);
        end;
      MAINTHREAD_EXEC_EVENT:
        with Event.user do
        begin
          TMainThreadExecProc(data1)(data2);
        end;

      otherwise
      begin
        ;
      end;
    end; // case
  end; // while

  if Assigned(Joy) then
    Joy.Update;

end;

procedure MainThreadExec(Proc: TMainThreadExecProc; Data: Pointer);
var
  Event: TSDL_Event;
begin
  with Event.user do
  begin
    type_ := MAINTHREAD_EXEC_EVENT;
    code  := 0;     // not used at the moment
    data1 := @Proc;
    data2 := Data;
  end;
  SDL_PushEvent(@Event);
end;

end.
