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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/ultrastardx.dpr $
 * $Id: ultrastardx.dpr 3131 2015-09-07 00:11:32Z basisbit $
 *}

program ultrastardx;

{$IFDEF MSWINDOWS}
  {$R '..\res\link.res' '..\res\link.rc'}
{$ENDIF}

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

{$IFDEF MSWINDOWS}
  // Set global application-type (GUI/CONSOLE) switch for Windows.
  // CONSOLE is the default for FPC, GUI for Delphi, so we have
  // to specify one of the two in any case.
  {$IFDEF CONSOLE}
    {$APPTYPE CONSOLE}
  {$ELSE}
    {$APPTYPE GUI}
  {$ENDIF}
{$ENDIF}

uses
  //heaptrc,
  {$IFDEF Unix}
  cthreads,            // THIS MUST be the first used unit in FPC if Threads are used!!
                       // (see http://wiki.lazarus.freepascal.org/Multithreaded_Application_Tutorial)
  cwstring,            // Enable Unicode support
  {$ENDIF}

  {$IFNDEF FPC}
  ctypes                 in 'lib\ctypes\ctypes.pas', // FPC compatibility types for C libs
  {$ENDIF}

  //------------------------------
  //Includes - 3rd Party Libraries
  //------------------------------
  AnyAscii               in 'lib\anyascii\anyascii.pas',
  SQLiteTable3  in 'lib\SQLite\SQLiteTable3.pas',
  SQLite3       in 'lib\SQLite\SQLite3.pas',
  sdl2                   in 'lib\SDL2\sdl2.pas',
  SDL2_image             in 'lib\SDL2\SDL2_image.pas',
  //new work on current OpenGL implementation
  dglOpenGL              in 'lib\dglOpenGL\dglOpenGL.pas',
  UMediaCore_SDL         in 'media\UMediaCore_SDL.pas',

  freetype               in 'lib\freetype\freetype.pas',

  {$IFDEF UsePortaudio}
  portaudio              in 'lib\portaudio\portaudio.pas',
  UAudioCore_Portaudio   in 'media\UAudioCore_Portaudio.pas',
  {$ENDIF}
  {$IFDEF UseFFmpeg}
    avcodec             in 'lib\' + FFMPEG_DIR + '\avcodec.pas',
    avformat            in 'lib\' + FFMPEG_DIR + '\avformat.pas',
    avutil              in 'lib\' + FFMPEG_DIR + '\avutil.pas',
    rational            in 'lib\' + FFMPEG_DIR + '\rational.pas',
    avio                in 'lib\' + FFMPEG_DIR + '\avio.pas',
    swresample          in 'lib\' + FFMPEG_DIR + '\swresample.pas',
    swscale             in 'lib\' + FFMPEG_DIR + '\swscale.pas',
    UMediaCore_FFmpeg   in 'media\UMediaCore_FFmpeg.pas',
  {$ENDIF}  // UseFFmpeg

  {$IFDEF MSWINDOWS}
  {$IFDEF FPC}
  Windows,
  {$ENDIF}
  {$ENDIF}

  {$IFDEF DARWIN}
  PseudoThread  in 'macos\PseudoThread.pas',
  {$ENDIF}

  //------------------------------
  //Includes - Menu System
  //------------------------------
  UDisplay               in 'menu\UDisplay.pas',
  UMenu                  in 'menu\UMenu.pas',


  //------------------------------
  //Includes - base
  //------------------------------
  UConfig           in 'base\UConfig.pas',
  
  UCommon           in 'base\UCommon.pas',
  URenderer         in 'base\URenderer.pas',
  URenderer_OpenGL  in 'base\URenderer_OpenGL.pas',
  UGraphic          in 'base\UGraphic.pas',
  ULanguage         in 'base\ULanguage.pas',
  UMain             in 'base\UMain.pas',
  UReview           in 'base\UReview.pas',
  URecord           in 'base\URecord.pas',
  UTime             in 'base\UTime.pas',
  USong             in 'base\USong.pas',
  USongs            in 'base\USongs.pas',
  UIni              in 'base\UIni.pas',
  UImage            in 'base\UImage.pas',
  ULog              in 'base\ULog.pas',
  UJoystick         in 'base\UJoystick.pas',
  UDataBase         in 'base\UDataBase.pas',
  UPlaylist         in 'base\UPlaylist.pas',
  UCommandLine      in 'base\UCommandLine.pas',
  UTestScript       in 'base\UTestScript.pas',
  URingBuffer       in 'base\URingBuffer.pas',
  UPathUtils        in 'base\UPathUtils.pas',
  UNote             in 'base\UNote.pas',
  UBeatTimer        in 'base\UBeatTimer.pas',

  UText             in 'base\UText.pas',
  UUnicodeUtils     in 'base\UUnicodeUtils.pas',
  UUnicodeStringHelper in 'base\uunicodestringhelper',
  UFont             in 'base\UFont.pas',
  UTextEncoding     in 'base\UTextEncoding.pas',

  UPath             in 'base\UPath.pas',
  UFilesystem       in 'base\UFilesystem.pas',


  UParty            in 'base\UParty.pas',
  UPartyHold        in 'base\UPartyHold.pas',
  UPartyRules       in 'base\UPartyRules.pas',
  UPartyQuiz        in 'base\UPartyQuiz.pas',
  UPartyScores      in 'base\UPartyScores.pas',
  URanks            in 'base\URanks.pas',
  UPartyTitles      in 'base\UPartyTitles.pas',
  USinging          in 'base\USinging.pas',

  //------------------------------
  //Includes - Platform
  //------------------------------

  UPlatform         in 'base\UPlatform.pas',
{$IF Defined(MSWINDOWS)}
  UPlatformWindows  in 'base\UPlatformWindows.pas',
{$ELSEIF Defined(DARWIN)}
  UPlatformMacOS   in 'base\UPlatformMacOS.pas',
{$ELSEIF Defined(UNIX)}
  UPlatformLinux    in 'base\UPlatformLinux.pas',
{$IFEND}

  //------------------------------
  //Includes - Media
  //------------------------------

  UMusic                    in 'base\UMusic.pas',
  UAudioPlaybackBase        in 'media\UAudioPlaybackBase.pas',
{$IF Defined(UsePortaudioPlayback) or Defined(UseSDLPlayback)}
  UFFT                      in 'lib\fft\UFFT.pas',
  UAudioPlayback_SoftMixer  in 'media\UAudioPlayback_SoftMixer.pas',
{$IFEND}
  UAudioConverter           in 'media\UAudioConverter.pas',

  //******************************
  //Pluggable media modules
  // The modules are prioritized as in the include list below.
  // This means the first entry has highest priority, the last lowest.
  //******************************

{$IFDEF UseFFmpegVideo}
  UVideo                    in 'media\UVideo.pas',
{$ENDIF}
{$IFDEF UseSDLInput}
  UAudioInput_SDL           in 'media\UAudioInput_SDL.pas',
{$ENDIF}
{$IFDEF UseSDLPlayback}
  UAudioPlayback_SDL        in 'media\UAudioPlayback_SDL.pas',
{$ENDIF}
{$IFDEF UsePortaudioInput}
  UAudioInput_Portaudio     in 'media\UAudioInput_Portaudio.pas',
{$ENDIF}
{$IFDEF UsePortaudioPlayback}
  UAudioPlayback_Portaudio  in 'media\UAudioPlayback_Portaudio.pas',
{$ENDIF}
{$IFDEF UseFFmpegDecoder}
  UAudioDecoder_FFmpeg      in 'media\UAudioDecoder_FFmpeg.pas',
{$ENDIF}
  // fallback dummy, must be last
  UMedia_dummy              in 'media\UMedia_dummy.pas',

  //------------------------------
  //Includes - Screens
  //------------------------------
  UScreenLoading          in 'screens\UScreenLoading.pas',
  UScreenMain             in 'screens\UScreenMain.pas',
  UUIScreen               in 'ui\UUIScreen.pas',
  UScreenSongs            in 'screens\UScreenSongs.pas',
  UScreenPlayers          in 'screens\UScreenPlayers.pas',
  UScreenProfileEdit      in 'screens\UScreenProfileEdit.pas',
  UScreenKeys             in 'screens\UScreenKeys.pas',
  UScreenSingController   in 'screens\controllers\UScreenSingController.pas',
  UCanvas                 in 'ui\UCanvas.pas',
  USingHud                in 'ui\USingHud.pas',
  USongArt                in 'ui\USongArt.pas',
  UProfiles               in 'base\UProfiles.pas',
  USetups                 in 'base\USetups.pas',
  UWebClient              in 'base\UWebClient.pas',
  UWebServer              in 'base\UWebServer.pas',
  UCompanion              in 'base\UCompanion.pas',
  UQRCode                 in 'base\UQRCode.pas',
  UPhoneAccess            in 'base\UPhoneAccess.pas',
  UPhoneRelay             in 'base\UPhoneRelay.pas',
  UPhone                  in 'base\UPhone.pas',
  UUpdate                 in 'base\UUpdate.pas',
  UScreenUpNext           in 'screens\UScreenUpNext.pas',
  UScreenSync             in 'screens\UScreenSync.pas',
  UScreenSingView         in 'screens\views\UScreenSingView.pas',
  UScreenReview           in 'screens\UScreenReview.pas',
  UScreenResults          in 'screens\UScreenResults.pas',
  UScreenSettings         in 'screens\UScreenSettings.pas',
  UScreenParty            in 'screens\UScreenParty.pas',
  UScreenPartyQuiz        in 'screens\UScreenPartyQuiz.pas',
  UScreenHighScores       in 'screens\UScreenHighScores.pas',
  UScreenStatMain         in 'screens\UScreenStatMain.pas',
  UPopup                  in 'ui\UPopup.pas',

  UScreenAbout            in 'screens\UScreenAbout.pas',

  SysUtils;

var
  I: integer;
  Report: string;
  Trace: TBacktraceStrFunc;

begin
  try
    Main;
  except
    on E: Exception do
    begin
      Report := E.ClassName + ': ' + E.Message;
      Trace := Platform.GetBackTraceFunction();
      Report := Report + LineEnding + Trace(ExceptAddr);
      for I := 0 to ExceptFrameCount - 1 do
        Report := Report + LineEnding + Trace(ExceptFrames[I]);
      Log.LogError(Report, 'Crash');
      // nobody could close the message of a test that runs unseen
      if SysUtils.GetEnvironmentVariable('USDX_HIDDEN') = '' then
        ShowMessage('Sorry, the game had to stop.' + LineEnding +
          'What happened is written in Error.log in the folder of the game:' + LineEnding + LineEnding + Report, mtError);
      Halt(1);
    end;
  end;
end.
