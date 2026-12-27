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
 * $URL: https://ultrastardx.svn.sourceforge.net/svnroot/ultrastardx/trunk/src/base/UGraphic.pas $
 * $Id: UGraphic.pas 2339 2010-05-05 07:22:17Z canni0 $
 *}

unit UGraphic;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  sdl2,
  UText,
  UConfig,
  UCommon,
  ULog,
  UIni,
  SysUtils,
  UImage,
  USongs,
  UMusic,
  URenderer,
  UScreenLoading,
  UScreenMain,
  UScreenSongs,
  UScreenPlayers,
  UScreenProfileEdit,
  UScreenKeys,
  UScreenSettings,
  UScreenSingController,
  UScreenResults,
  UScreenReview,
  UScreenHighScores,
  UScreenUpNext,
  UScreenSync,
  UScreenParty,
  UScreenPartyQuiz,
  UScreenAbout,
  UScreenStatMain,
  UUIScreen;

var
  Screen:         PSDL_Window;

  RenderW:    integer;
  RenderH:    integer;
  ScreenW:    integer;
  ScreenH:    integer;
  PixelW: single; // Width of a screen pixel on the 800x600 grid
  PixelH: single; // Height of a screen pixel on the 800x600 grid
  VertexW: single; // Width of an 800x600 vertex unit in screen pixels
  VertexH: single; // Height of an 800x600 vertex unit in screen pixels

  ScreenLoading:      TScreenLoading;
  ScreenMain:         TScreenMain;
  ScreenSongs:        TScreenSongs;
  ScreenPlayers:      TScreenPlayers;
  ScreenProfileEdit:  TScreenProfileEdit;
  ScreenKeys:         TScreenKeys;
  ScreenSing:         TScreenSingController;
  ScreenResults:      TScreenResults;
  ScreenReview:       TScreenReview;
  ScreenHighScores:   TScreenHighScores;
  ScreenUpNext:       TScreenUpNext;
  ScreenSync:         TScreenSync;
  ScreenParty:        TScreenParty;
  ScreenPartyQuiz:    TScreenPartyQuiz;
  ScreenSettings:     TScreenSettings;
  ScreenStatMain:     TScreenStatMain;
  ScreenAbout:        TScreenAbout;

procedure Initialize3D (Title: string);
procedure Finalize3D;

procedure InitializeScreen;
procedure LoadLoadingScreen;
procedure LoadScreens(Title: string);
procedure UnloadScreens;

procedure RequestSongReload;
procedure ReloadSongsIfRequested;

procedure ApplyFullScreen; // after a change of Ini.FullScreen or Ini.Display
procedure SwitchFullScreen(Value: boolean); // on the display where the window is
procedure OnWindowResized(W, H: integer);
procedure CalculateScreenMetrics;

implementation


uses
  USongArt,
  UCompanion,
  UProfiles,
  UParty,
  Classes,
  Math,
  UDisplay,
  UCommandLine,
  UMenu,
  UPathUtils,
  UPlaylist,
  UPopup;

procedure WarmCovers; forward;

procedure LoadFontTextures;
begin
  Log.LogStatus('Building Fonts', 'LoadTextures');
  BuildFonts;
end;

procedure UnloadFontTextures;
begin
  Log.LogStatus('Kill Fonts', 'UnloadFontTextures');
  KillFonts;
end;

const
  WINDOW_ICON = 'icons/ultrastardx-icon.png';

procedure Initialize3D (Title: string);
var
  Icon: PSDL_Surface;
begin
  Log.LogStatus('SDL_Init', 'UGraphic.Initialize3D');
  if ( SDL_InitSubSystem(SDL_INIT_VIDEO) = -1 ) then
  begin
    Log.LogCritical('SDL_Init Failed', 'UGraphic.Initialize3D');
  end;
  PreInitRenderer;
  InitializeScreen;
  InitRenderer;
  Renderer.Blend := true;
  Renderer.DepthTest := true;
  Renderer.SetOrthographicProjection(0, RenderW, RenderH, 0, -1, 100);
  Renderer.VSync := true;

  // the window is created hidden, otherwise it flickers while OpenGL starts
  if GetEnvironmentVariable('USDX_HIDDEN') = '' then // for test scripts in the background
    SDL_ShowWindow(Screen);
  if Ini.FullScreen then
    ApplyFullScreen;

  // load icon image (must be 32x32 for win32)
  Icon := LoadImage(ResourcesPath.Append(WINDOW_ICON));
  if (Icon <> nil) then
  begin
    SDL_SetWindowIcon(Screen, Icon);
    SDL_FreeSurface(Icon);
  end;

  SDL_SetWindowTitle(Screen, PChar(Title));

  // Note: do not initialize video modules earlier. They might depend on some
  // SDL video functions or OpenGL extensions initialized in InitializeScreen()
  InitializeVideo();

  Log.LogStatus('TDisplay.Create', 'UGraphic.Initialize3D');
  Display := TDisplay.Create;

  Log.LogStatus('Loading Font Textures', 'UGraphic.Initialize3D');
  LoadFontTextures();

  // Show the Loading Screen
  Log.LogStatus('Loading Loading Screen', 'UGraphic.Initialize3D');
  LoadLoadingScreen;

  // Songs
  Log.LogStatus('Creating Song Array', 'Initialization');
  Songs := TSongs.Create;

  Log.LogStatus('Creating 2nd Song Array', 'Initialization');
  CatSongs := TCatSongs.Create;

  CatSongs.Refresh;
  WarmCovers;

  // this would be run in the loadingthread
  Log.LogStatus(' Loading Screens', 'UGraphic.Initialize3D');
  LoadScreens(Title);

  SongArtWait(2000);
  SDL_SetWindowTitle(Screen, PChar(Title));
  Display.CurrentScreen^.FadeTo( @ScreenMain );

  Log.BenchmarkEnd(2);
  Log.LogBenchmark('--> Loading Screens', 2);

  Log.LogStatus('Finish', 'Initialize3D');
end;

procedure Finalize3D;
begin
  UnloadScreens;
  UnloadFontTextures;
  Renderer.Free;
  SDL_QuitSubSystem(SDL_INIT_VIDEO);
end;

// SDL_WINDOWPOS_CENTERED_DISPLAY
function CenterOf(DisplayIndex: integer): integer;
begin
  Result := integer(SDL_WINDOWPOS_CENTERED) or DisplayIndex;
end;

procedure TakeWindowSize;
begin
  SDL_GetWindowSize(Screen, @ScreenW, @ScreenH);
  CalculateScreenMetrics;
end;

procedure InitializeScreen;
var
  W, H: integer;
begin
  if not ParseResolutionString(Params.CustomResolution, W, H) then
  begin
    W := Ini.WindowW;
    H := Ini.WindowH;
  end;
  case Params.ScreenMode of
    scmFullscreen: Ini.FullScreen := true;
    scmWindowed: Ini.FullScreen := false;
  end;
  Ini.ScreenOnce := Params.ScreenMode <> scmDefault;

  PreInitRenderer;
  Log.LogStatus('Creating window', 'InitializeScreen');
  Screen := SDL_CreateWindow('UltraStar Deluxe loading...', CenterOf(Ini.Display), CenterOf(Ini.Display), W, H,
    SDL_WINDOW_OPENGL or SDL_WINDOW_RESIZABLE or SDL_WINDOW_HIDDEN);
  if Screen = nil then
    Log.LogCritical('Creating window failed', 'InitializeScreen');

  // the virtual size
  RenderW := 800;
  RenderH := 600;
  TakeWindowSize;
end;

// full screen is a window without a frame over the whole display, the
// resolution of the display never changes
procedure ApplyFullScreen;
begin
  if SDL_GetWindowFlags(Screen) and SDL_WINDOW_FULLSCREEN <> 0 then
    SDL_SetWindowFullscreen(Screen, 0);
  if SDL_GetWindowDisplayIndex(Screen) <> Ini.Display then
  begin
    SDL_SetWindowSize(Screen, Ini.WindowW, Ini.WindowH);
    SDL_SetWindowPosition(Screen, CenterOf(Ini.Display), CenterOf(Ini.Display));
  end;
  if Ini.FullScreen then
    SDL_SetWindowFullscreen(Screen, SDL_WINDOW_FULLSCREEN_DESKTOP);
  TakeWindowSize;
  if Assigned(Display) then
    Display.OnWindowResized;
end;

procedure SwitchFullScreen(Value: boolean);
begin
  Ini.Display := Max(0, SDL_GetWindowDisplayIndex(Screen));
  Ini.FullScreen := Value;
  Ini.ScreenOnce := false;
  ApplyFullScreen;
end;

procedure OnWindowResized(W, H: integer);
begin
  // events of a change that is over already would bring a wrong size
  TakeWindowSize;
  if SDL_GetWindowFlags(Screen) and (SDL_WINDOW_MAXIMIZED or SDL_WINDOW_MINIMIZED or SDL_WINDOW_FULLSCREEN) = 0 then
    Ini.WindowResized(ScreenW, ScreenH);
  if Assigned(Display) then
    Display.OnWindowResized;
end;

procedure CalculateScreenMetrics;
begin
  PixelW := RenderW / ScreenW;
  PixelH := RenderH / ScreenH;
  VertexW := ScreenW / RenderW;
  VertexH := ScreenH / RenderH;
end;

procedure LoadLoadingScreen;
begin
  ScreenLoading := TScreenLoading.Create;
  ScreenLoading.OnShow;
  Display.CurrentScreen := @ScreenLoading;
  Renderer.SwapBuffers;
  ScreenLoading.Draw;
  Display.Draw;
  Renderer.SwapBuffers;
end;

procedure LoadScreens(Title: string);
  procedure SetLoadingTitle(const Value: string);
  var
    Event: TSDL_Event;
  begin
    Log.LogDebug(Value, 'UGraphic.LoadScreens');
    if Assigned(ScreenLoading) then
      ScreenLoading.NextScreen;
    while SDL_PollEvent(@Event) <> 0 do
      ;
  end;

begin
  SetLoadingTitle('Loading the menus');
  Popup := TPopup.Create;
  ScreenMain := TScreenMain.Create;
  ScreenSongs := TScreenSongs.Create;
  ScreenPlayers := TScreenPlayers.Create;
  ScreenProfileEdit := TScreenProfileEdit.Create;
  ScreenKeys := TScreenKeys.Create;
  ScreenResults := TScreenResults.Create;
  ScreenReview := TScreenReview.Create;
  ScreenHighScores := TScreenHighScores.Create;
  ScreenUpNext := TScreenUpNext.Create;
  ScreenSync := TScreenSync.Create;
  ScreenSettings := TScreenSettings.Create;
  ScreenParty := TScreenParty.Create;
  ScreenPartyQuiz := TScreenPartyQuiz.Create;
  ScreenStatMain := TScreenStatMain.Create;
  ScreenAbout := TScreenAbout.Create;
  SDL_SetWindowTitle(Screen, PChar(Title));
end;

var
  SongReloadRequested: boolean = false;

// done later by the main loop, the request comes from the input handling of a screen
procedure RequestSongReload;
begin
  SongReloadRequested := true;
end;

procedure ShowScreenAfterSongReload(Screen: PMenu);
begin
  Display.CurrentScreen := Screen;
  Screen^.OnShow;
  Screen^.OnShowFinish;
  Screen^.ShowFinish := true;
end;

// loads all covers in the background
procedure WarmCovers;
var
  I: integer;
begin
  for I := 0 to High(CatSongs.Song) do
    SongArtWarm(CatSongs.Song[I]);
end;

procedure ReloadSongsIfRequested;
var
  From: PMenu;
begin
  if not SongReloadRequested or (Display = nil) then
    Exit;

  // wait until a screen transition is finished
  if Assigned(Display.NextScreen) then
    Exit;

  SongReloadRequested := false;

  From := Display.CurrentScreen;
  if (From <> @ScreenSongs) and (From <> @ScreenMain) and (From <> @ScreenSettings) then
    Exit;

  ScreenSongs.BeforeReload;
  if Assigned(Companion) then
    Companion.SongsChanged;

  if From = @ScreenSettings then
    From^.OnHide; // closes the microphones
  Display.CurrentScreen := @ScreenLoading;
  ScreenLoading.OnShow;

  Songs.ReloadSongList;

  // the playlists store indices into CatSongs
  if (PlaylistMan <> nil) then
    PlaylistMan.SongListReloaded;
  Profiles.ForgetStats;
  ScreenSongs.AfterReload;
  WarmCovers;

  ScreenLoading.OnHide;

  ShowScreenAfterSongReload(From);
end;

procedure UnloadScreens;
begin
  FreeAndNil(ScreenMain);
  FreeAndNil(ScreenSongs);
  FreeAndNil(ScreenPlayers);
  FreeAndNil(ScreenProfileEdit);
  FreeAndNil(ScreenKeys);
  FreeAndNil(ScreenSing);
  FreeAndNil(ScreenResults);
  FreeAndNil(ScreenReview);
  FreeAndNil(ScreenHighScores);
  FreeAndNil(ScreenUpNext);
  FreeAndNil(ScreenSync);
  FreeAndNil(ScreenSettings);
  FreeAndNil(ScreenParty);
  FreeAndNil(ScreenPartyQuiz);
  FreeAndNil(ScreenStatMain);
  FreeAndNil(ScreenAbout);
  FreeAndNil(Popup);
end;

end.
