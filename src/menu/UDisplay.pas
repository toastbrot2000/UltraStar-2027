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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/menu/UDisplay.pas $
 * $Id: UDisplay.pas 3150 2015-10-20 00:07:57Z basisbit $
 *}

unit UDisplay;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  Math,
  sdl2,
  SysUtils,
  UMenu,
  UPath,
  UMusic,
  URenderer;

type
  TDisplay = class
    private

      // fade-to-black
      BlackScreen:   boolean;

      FadeFailed:    boolean;  // true if fading is possible (enough memory, etc.)
      FadeStartTime: cardinal; // time when fading starts, 0 means that the fade texture must be initialized
      DoneOnShow:    boolean;  // true if passed onShow after fading

      FadeTex:  TTexture;
      TexW, TexH:    Cardinal;
 
      FPSCounter:    cardinal;
      NextFPSSwap:   cardinal;

      OSD_LastError: string;

      fMouseTime:    cardinal; // last time the mouse moved, 0 = not yet
      fMouseShown:   boolean;

      procedure ShowMouse;
      procedure DrawDebugInformation;

    public
      NextScreen:          PMenu;
      CurrentScreen:       PMenu;

      constructor Create;
      destructor  Destroy; override;

      procedure InitFadeTextures();

      procedure SaveScreenShot;
      procedure HandleSDLScreenshotKey(Key: cardinal; KeyModifiers: word);

      function  Draw: boolean;
      procedure Quit; // fades to black and ends the game

      // TODO rewrite ParseInput to include handling/suppressing input as return, use KeepGoing as by-reference
      { checks if display is handling the passed key in ParseInput. calls HandleInput of cur or next Screen if assigned }
      function ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown : boolean; out SuppressKey: boolean): boolean;

      { calls ParseInput of cur or next Screen if assigned }
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown : boolean): boolean;

      { calls ParseMouse of cur or next Screen if assigned }
      function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;

      procedure MouseMoved;

      { fades to specific screen (playing specified sound) }
      function FadeTo(Screen: PMenu; const aSound: TSoundEffect = nil): PMenu;

      { abort fading to the current screen, may be used in OnShow, or during fade process }
      procedure AbortScreenChange;

      { called when the window has been resized }
      procedure OnWindowResized(); virtual;

      property MouseVisible: boolean read fMouseShown;

  end;

var
  Display: TDisplay;
  LastFPS:       cardinal;

const
  { constants for screen transition
    time in milliseconds }
  FADE_DURATION = 400;
  MOUSE_TIME = 3000; // the pointer disappears after this time without movement

implementation

uses
  UText,
  StrUtils,
  UCommandLine,
  UGraphic,
  UIni,
  UImage,
  ULog,
  UMain,
  UPopup,
  UTime,
  ULanguage,
  UPathUtils
  {$IFDEF MSWINDOWS}
  ,Windows
  {$ENDIF}
  ;

{$IFDEF MSWINDOWS}
const
  PRINTSCREEN_HOTKEY_ID = 1;
  {$IFNDEF MOD_NOREPEAT}
  MOD_NOREPEAT = $4000;
  {$ENDIF}

var
  PrintScreenHotKeyRegistered: boolean = false;
  PrintScreenHookInstalled: boolean = false;

procedure HandlePrintScreenHotKey(Data: Pointer);
begin
  if Assigned(Display) then
    Display.SaveScreenShot;
end;

procedure PrintScreenWindowsMessageHook(userdata, hWnd: Pointer; mesage: UInt32; wParam: UInt64; lParam: SInt64); cdecl;
begin
  if (mesage = WM_HOTKEY) and (wParam = PRINTSCREEN_HOTKEY_ID) then
  begin
    MainThreadExec(@HandlePrintScreenHotKey, nil);
  end;
end;

procedure RegisterPrintScreenHotKey;
begin
  if not PrintScreenHookInstalled then
  begin
    SDL_SetWindowsMessageHook(@PrintScreenWindowsMessageHook, nil);
    PrintScreenHookInstalled := true;
  end;

  if not PrintScreenHotKeyRegistered then
    PrintScreenHotKeyRegistered := RegisterHotKey(0, PRINTSCREEN_HOTKEY_ID, MOD_NOREPEAT, VK_SNAPSHOT);
end;

procedure UnregisterPrintScreenHotKey;
begin
  if PrintScreenHotKeyRegistered then
  begin
    UnregisterHotKey(0, PRINTSCREEN_HOTKEY_ID);
    PrintScreenHotKeyRegistered := false;
  end;

  if PrintScreenHookInstalled then
  begin
    SDL_SetWindowsMessageHook(nil, nil);
    PrintScreenHookInstalled := false;
  end;
end;
{$ENDIF}

procedure TDisplay.HandleSDLScreenshotKey(Key: cardinal; KeyModifiers: word);
begin
  {$IFDEF MSWINDOWS}
  // RegisterHotKey owns unmodified PrintScreen only. Keep SDL handling for
  // modified keys and as a fallback if native registration failed.
  if PrintScreenHotKeyRegistered and (Key = SDLK_PRINTSCREEN) and
    ((KeyModifiers and (KMOD_CTRL or KMOD_SHIFT or KMOD_ALT or KMOD_GUI)) = 0) then
    Exit;
  {$ENDIF}
  SaveScreenShot;
end;

constructor TDisplay.Create;
begin
  inherited Create;


  NextScreen          := nil;
  BlackScreen         := false;

  // init fade
  FadeStartTime := 0;
  FadeFailed  := false;
  DoneOnShow  := false;

  InitFadeTextures();

  // set LastError for OSD to No Error
  OSD_LastError := 'No Errors';

  {$IFDEF MSWINDOWS}
  RegisterPrintScreenHotKey;
  {$ENDIF}
end;

destructor TDisplay.Destroy;
begin
  FadeTex.Free;
  {$IFDEF MSWINDOWS}
  UnregisterPrintScreenHotKey;
  {$ENDIF}
  inherited Destroy;
end;

procedure TDisplay.InitFadeTextures();
begin
  TexW := ScreenW;
  TexH := ScreenH;
  FadeTex := Renderer.CreateTexture(nil, PATH_NONE, TexW, TexH, TEXTURE_TYPE_PLAIN);
end;

procedure TDisplay.Quit;
begin
  BlackScreen := true;
end;

function TDisplay.Draw: boolean;
var
  FadeStateSquare: real;
  FadeW, FadeH:    real;
  FadeCopyW, FadeCopyH: integer;

begin
  Result := true;
  ShowMouse;

  Renderer.SetViewPort(0, 0, ScreenW, ScreenH);

  if (not assigned(NextScreen)) and (not BlackScreen) then
  begin
    CurrentScreen.Draw;

    if PopupVisible then
      Popup.Draw;

    FadeStartTime := 0;
  end
  else
  begin
    if not FadeFailed then
    begin
      // create fading texture if we're just starting
      if FadeStartTime = 0 then
      begin
        // draw screen that will be faded
        CurrentScreen.Draw;

        // clear OpenGL errors, otherwise fading might be disabled due to some
        // older errors in previous OpenGL calls.
        Renderer.GetError();

        FadeCopyW := ScreenW;
        FadeCopyH := ScreenH;

        // it is possible that our fade textures are too small after a window
        // resize. In that case resize the fade texture to fit the requirements.
        if (TexW < FadeCopyW) or (TexH < FadeCopyH) then
        begin
          FreeAndNil(FadeTex);
          InitFadeTextures();
        end;

        // copy screen to texture
        FadeTex.CopyFrameBuffer(0, 0, FadeCopyW, FadeCopyH);

        if (Renderer.Error) then
        begin
          FadeFailed := true;
          Log.LogError('Fading disabled: $' + IntToHex(Renderer.GetErrorCode(), 4), 'TDisplay.Draw');
        end;

        if not BlackScreen and not DoneOnShow then
        begin
          NextScreen.OnShow;
          DoneOnShow := true;
        end;


        FadeStartTime := SDL_GetTicks;
      end; // end texture creation in first fading step

      if not BlackScreen then
      begin
        NextScreen.Draw; // draw next screen
      end
      else
      begin
        // draw black screen
        Renderer.SetClearColor(0, 0, 0, 1);
        Renderer.ClearFrameBuffer(CLEAR_COLOR or CLEAR_DEPTH);
      end;

      // and draw old screen over it... slowly fading out
      FadeStateSquare := sqr((SDL_GetTicks - FadeStartTime) / FADE_DURATION);

      if (FadeStateSquare < 1) then
      begin
        FadeW := ScreenW/TexW;
        FadeH := ScreenH/TexH;
        with FadeTex do
        begin
          X := 0;
          Y := 0;
          W := RenderW;
          H := RenderH;
          Alpha := 1 - FadeStateSquare;
          TexX1 := (0+FadeStateSquare/2)*FadeW;
          TexY1 := (1-FadeStateSquare/2)*FadeH;
          TexX2 := (1-FadeStateSquare/2)*FadeW;
          TexY2 := (0+FadeStateSquare/2)*FadeH;
        end;
        Renderer.DepthTest := false;
        Renderer.DrawTexture(FadeTex);
        Renderer.DepthTest := true;
      end;
    end

    // there is no need to init next screen if it is a black screen
    else if not BlackScreen then
    begin
      NextScreen.OnShow;
    end;

    if ((FadeStartTime + FADE_DURATION < SDL_GetTicks) or
        FadeFailed) then
    begin
      // fade out complete...
      FadeStartTime := 0;
      DoneOnShow := false;
      CurrentScreen.onHide;
      CurrentScreen.ShowFinish := false;
      CurrentScreen := NextScreen;
      NextScreen := nil;
      if not BlackScreen then
      begin
        CurrentScreen.OnShowFinish;
        CurrentScreen.ShowFinish := true;
      end
      else
      begin
        Result := false;
        Exit;
      end;
    end;
  end; // if

  // Draw OSD only on first Screen if Debug Mode is enabled
  if (Ini.Debug or Params.Debug) then
  begin
    DrawDebugInformation;
  end;

end;

procedure TDisplay.MouseMoved;
begin
  fMouseTime := SDL_GetTicks;
  ShowMouse;
end;

// not while somebody sings, and not if nobody touches it
procedure TDisplay.ShowMouse;
var
  Visible: boolean;
begin
  Visible := (fMouseTime <> 0) and (SDL_GetTicks - fMouseTime < MOUSE_TIME) and
    not ((CurrentScreen = @ScreenSing) and Assigned(ScreenSing) and not ScreenSing.Paused);
  if Visible = fMouseShown then
    Exit;
  fMouseShown := Visible;
  SDL_ShowCursor(Ord(Visible));
end;

function TDisplay.ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown : boolean; out SuppressKey: boolean): boolean;
begin
  if (assigned(NextScreen)) then
    Result := NextScreen^.ShouldHandleInput(PressedKey, CharCode, PressedDown, SuppressKey)
  else if (assigned(CurrentScreen)) then
    Result := CurrentScreen^.ShouldHandleInput(PressedKey, CharCode, PressedDown, SuppressKey)
  else
    Result := True;
end;

function TDisplay.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown : boolean): boolean;
begin
  if (assigned(NextScreen)) then
    Result := NextScreen^.ParseInput(PressedKey, CharCode, PressedDown)
  else if (assigned(CurrentScreen)) then
    Result := CurrentScreen^.ParseInput(PressedKey, CharCode, PressedDown)
  else
    Result := True;
end;

function TDisplay.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
begin
  if (assigned(NextScreen)) then
    Result := NextScreen^.ParseMouse(MouseButton, BtnDown, X, Y)
  else
  if (assigned(CurrentScreen)) then
    Result := CurrentScreen^.ParseMouse(MouseButton, BtnDown, X, Y)
  else
    Result := True;
end;

{ abort fading to the next screen, may be used in OnShow, or during fade process }
procedure TDisplay.AbortScreenChange;
  var
    Temp: PMenu;
begin
  // this is some kind of "hack" it is based on the
  // code that is used to change the screens in TDisplay.Draw
  // we should rewrite this whole behaviour, as it is not well
  // structured and not well extendable. Also we should offer
  // a possibility to change screens to plugins
  // change this code when restructuring is done
  if (assigned(NextScreen)) then
  begin
    // we have to swap the screens
    Temp := CurrentScreen;
    CurrentScreen := NextScreen;
    NextScreen := Temp;

    // and call the OnShow procedure of the previous screen
    // because it was already called by default fade procedure
    NextScreen.OnShow;
    
  end;
end;

{ fades to specific screen (playing specified sound)
  returns old screen }
function TDisplay.FadeTo(Screen: PMenu; const aSound: TSoundEffect = nil): PMenu;
begin
  Result := CurrentScreen;
  if (Result <> nil) then
  begin
    if (aSound <> nil) then
      Result.FadeTo(Screen, aSound)
    else
      Result.FadeTo(Screen);
  end;
end;

procedure TDisplay.OnWindowResized();
begin
  if (assigned(NextScreen)) then NextScreen^.OnWindowResized()
  else if (assigned(CurrentScreen)) then CurrentScreen^.OnWindowResized()

end;

procedure TDisplay.SaveScreenShot;
var
  Num:        integer;
  FileName:   IPath;
  Prefix:     UTF8String;
  ScreenData: PByte;
  Surface:    PSDL_Surface;
  Success:    boolean;
  RowSize:    integer;
begin

  // Exit if Screenshot-path does not exist or read-only
  if (ScreenshotsPath.IsUnset) then
    Exit;

  for Num := 1 to 9999 do
  begin
    // fill prefix to 4 digits with leading '0', e.g. '0001'
    Prefix := Format('screenshot%.4d', [Num]);
    FileName := ScreenshotsPath.Append(Prefix + '.jpg');
    if not FileName.Exists() then
      break;
  end;
  ScreenData := Renderer.GetFrameBufferData(RowSize);

  // on big endian machines (powerpc) this may need to be changed to
  // Needs to be tested. KaMiSchi Sept 2008
  // in this case one may have to add " glext, " to the list of used units
  //  glReadPixels(0, 0, ScreenW, ScreenH, GL_BGR, GL_UNSIGNED_BYTE, ScreenData);
  Surface := SDL_CreateRGBSurfaceFrom(
      ScreenData, ScreenW, ScreenH, 24, RowSize,
      $0000FF, $00FF00, $FF0000, 0);

   Success := WriteJPGImage(FileName, Surface, 95);
  //  Success := WriteBMPImage(FileName, Surface);
  //Success := WritePNGImage(FileName, Surface);
  if Success then
    Popup.Info(Format(Language.Translate('SCREENSHOT_SAVED'), [FileName.GetName.ToUTF8()]))
  else
    Popup.Error(Language.Translate('SCREENSHOT_FAILED'));

  SDL_FreeSurface(Surface);
  FreeMem(ScreenData);

end;

//------------
// DrawDebugInformation - procedure draw fps and some other informations on screen
//------------
procedure TDisplay.DrawDebugInformation;
var
  Ticks: cardinal;
begin
  Renderer.DepthTest := false;
  // Some White Background for information
  Renderer.DrawQuad(690, 0, 0, 110, 35, 1, 1, 1, 0.5);

  // set font specs
  SetFontFamily(0);
  SetFontStyle(ftRegular);
  SetFontSize(21);
  SetFontItalic(false);
  SetFontColor(0, 0, 0, 1);

  // calculate fps
  Ticks := SDL_GetTicks();
  if (Ticks >= NextFPSSwap) then
  begin
    LastFPS := FPSCounter * 4;
    FPSCounter := 0;
    NextFPSSwap := Ticks + 250;
  end;

  Inc(FPSCounter);

  // draw text

  // fps
  SetFontPos(695, 0);
  PrintText ('FPS: ' + InttoStr(LastFPS));

  SetFontPos(695, 13);
  SetFontColor(0.8, 0.5, 0.2, 1);
  PrintText ('Game.Debug');
  Renderer.DepthTest := true;
end;

end.
