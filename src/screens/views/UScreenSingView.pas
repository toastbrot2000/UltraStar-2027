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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/screens/UScreenSing.pas $
 * $Id: UScreenSing.pas 3150 2015-10-20 00:07:57Z basisbit $
 *}

unit UScreenSingView;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  USingHud;

type
  // Draws the singing screen: picture or video, then names, notes and lyrics (USingHud)
  TScreenSingView = class
    private
      procedure DrawPicture;
      procedure DrawVideo;
      procedure Play;
    public
      Hud: TSingHud;

      constructor Create;
      destructor Destroy; override;
      function Draw: boolean;
  end;

implementation

uses
  sdl2,
  Math,
  UGraphic,
  UIni,
  UMusic,
  UNote,
  UParty,
  USinging,
  UScreenSingController,
  USong,
  USongs,
  URenderer;

constructor TScreenSingView.Create;
begin
  ScreenSing.fShowBackground := false;
  ScreenSing.fCurrentVideo := nil;
  ScreenSing.fMusicSync := TMusicSyncSource.Create();
  Hud := TSingHud.Create;
end;

destructor TScreenSingView.Destroy;
begin
  Hud.Free;
  inherited;
end;

// fills the screen, what does not fit is cut off
procedure TScreenSingView.DrawPicture;
var
  Wider: double; // than the screen
begin
  if ScreenSing.Tex_Background = nil then
    Exit;
  Wider := ScreenSing.Tex_BackgroundAspectRatio / (ScreenW / ScreenH);
  with ScreenSing.Tex_Background do
  begin
    W := RenderW * Max(1, Wider);
    H := RenderH / Min(1, Wider);
    X := (RenderW - W) / 2;
    Y := (RenderH - H) / 2;
    TexX1 := 0;
    TexX2 := 1;
    TexY1 := 0;
    TexY2 := 1;
    AlphaGradient := gdNone;
    Alpha := 1;
  end;
  Renderer.DrawTexture(ScreenSing.Tex_Background);
end;

procedure TScreenSingView.DrawVideo;
var
  VideoFrameTime: Extended;
begin
  if not Assigned(ScreenSing.fCurrentVideo) then
    Exit;
  // LyricsState.GetCurrentTime() would start the timer, so not before everything is there
  VideoFrameTime := CurrentSong.VideoGAP;
  if ScreenSing.ShowFinish then
    VideoFrameTime := VideoFrameTime + Max(LyricsState.GetCurrentTime(), CurrentSong.Start);
  ScreenSing.fCurrentVideo.GetFrame(VideoFrameTime);
  ScreenSing.fCurrentVideo.Draw;
end;

// moves the game on: hit notes, next line, end of the song
procedure TScreenSingView.Play;
var
  T: integer;
  Now: real;
  MedleyOver, Ending: boolean;
begin
  Now := LyricsState.GetCurrentTime();

  //the song was sung to the end?
  if (not ScreenSing.SungToEnd) and (not Singing.RapIsFree) then
  begin
    if Singing.Medley then
      Now := Now - ScreenSing.MedleyStart;
    ScreenSing.SungToEnd := true;
    for T := Low(CurrentSong.Tracks) to Min(PlayersPlay - 1, High(CurrentSong.Tracks)) do
      ScreenSing.SungToEnd := ScreenSing.SungToEnd and (Now >= GetTimeFromBeat(CurrentSong.Tracks[T].HighestScoredBeat));
  end;

  if not ScreenSing.ShowFinish then
    Exit;

  Now := LyricsState.GetCurrentTime();
  MedleyOver := Singing.Medley and (Now > ScreenSing.MedleyEnd);
  Ending := ScreenSing.FinishedMusic or MedleyOver or ((CurrentSong.Finish > 0) and (Now * 1000 > CurrentSong.Finish));

  // A voice reaches the game MicDelay later than the music (see
  // TLyricsState.UpdateBeats). When the music ends right after the last note,
  // its last moment would not be heard yet, so the lyrics clock runs on for
  // that long; no later note can count, the scoring stays behind the end.
  // Found by dgruss (github.com/dgruss) for UltraStar CE (commit e1978281, GPL-2.0-or-later);
  // this is a smaller version of our own for the one delay of this game.
  if not Ending then
    ScreenSing.TailEnd := -1
  else if not ScreenSing.FadeOut and (ScreenSing.TailEnd < 0) then
  begin
    ScreenSing.TailEnd := Now + Ini.MicDelay / 1000;
    ScreenSing.TailTicks := SDL_GetTicks + cardinal(Ini.MicDelay) + 500;
  end;

  if not Ending or (not ScreenSing.FadeOut and (Now < ScreenSing.TailEnd) and
     (integer(ScreenSing.TailTicks - SDL_GetTicks) > 0)) then
  begin
    // analyze song if not paused
    if (not ScreenSing.Paused) then
    begin
      Sing(ScreenSing);

      //Update Medley Stats
      if Singing.Medley and not ScreenSing.FadeOut then
        ScreenSing.UpdateMedleyStats(Now > GetTimeFromBeat(CurrentSong.Medley.EndBeat));
    end;
  end
  else if not ScreenSing.FadeOut then
    ScreenSing.Finish;
end;

function TScreenSingView.Draw: boolean;
begin
  if ScreenSing.fShowBackground then
    DrawPicture;
  DrawVideo;

  Play;

  Hud.Draw;

  if ScreenSing.Paused then
    SDL_Delay(8); // save electricity

  Result := true;
end;

end.
