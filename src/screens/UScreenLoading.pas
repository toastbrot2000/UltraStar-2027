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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/screens/UScreenLoading.pas $
 * $Id: UScreenLoading.pas 1939 2009-11-09 00:27:55Z s_alexander $
 *}

unit UScreenLoading;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  URenderer,
  SysUtils,
  sdl2;

type
  { The blue side moves over the orange one while the songs are read, along the
    same slanted line as on the results. }
  TScreenLoading = class(TMenu)
    private
      fShare:    array[0..2] of single; // folders, songs, screens
      fStatus:   UTF8String;
      fLastDraw: cardinal;
      fStar:     TTexture;
    public
      constructor Create; override;
      procedure OnShow; override;
      function Draw: boolean; override;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean; override;
      procedure SetDiscoveryProgress(Current, Total, SongsFound: integer);
      procedure SetSongLoadingProgress(Current, Total: integer);
      procedure NextScreen; // one more group of screens is ready
      procedure RefreshProgress(Force: boolean = false);
  end;

implementation

uses
  UCanvas,
  UCommon,
  UDisplay,
  UGraphic,
  ULanguage,
  UPath,
  UPathUtils;

const
  ScreenSteps = 1; // calls of NextScreen while the game starts

constructor TScreenLoading.Create;
begin
  inherited Create;
  // the star of the app icon
  fStar := Renderer.GetTexture(ResourcesPath.Append('icons').Append('star.png'), TEXTURE_TYPE_TRANSPARENT, 0);
end;

procedure TScreenLoading.OnShow;
begin
  inherited;
  FillChar(fShare, SizeOf(fShare), 0);
  fStatus := Language.Translate('SING_LOADING');
end;

function TScreenLoading.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
begin
  Result := true;
end;

function TScreenLoading.Draw: boolean;
var
  Share, Mid: single;
begin
  Result := true;
  Share := 0.25 * fShare[0] + 0.6 * fShare[1] + 0.15 * fShare[2];
  Renderer.DepthTest := false;
  BeginUI;
  Mid := UIW / 2;
  Box(-2, -2, UIW + 4, UIH + 4, 0, RGB($D8421D));
  // from one corner to the other, the line leans
  Slant(-180 + (UIW + 360) * Share, RGB($1F5BFF));
  Picture(fStar, Mid - 210, 190, 420, 420, 0);
  TextAt('UltraStar 2027', Mid, 760, 150, wtBlack, White, 1, alCenter);
  TextAt(fStatus, Mid, 850, 40, wtBold, White, 1, alCenter);
  EndUI;
  Renderer.DepthTest := true;
end;

procedure TScreenLoading.SetDiscoveryProgress(Current, Total, SongsFound: integer);
begin
  if Total > 0 then
    fShare[0] := Limit01(Current / Total);
  if SongsFound > 0 then
    fStatus := Format(Language.Translate('LOADING_FOUND'), [SongsFound]);
  RefreshProgress;
end;

procedure TScreenLoading.SetSongLoadingProgress(Current, Total: integer);
begin
  if Total > 0 then
  begin
    fShare[1] := Limit01(Current / Total);
    fStatus := Format(Language.Translate('LOADING_SONGS'), [Current, Total]);
  end;
  RefreshProgress;
end;

procedure TScreenLoading.NextScreen;
begin
  fShare[0] := 1;
  fShare[1] := 1;
  fShare[2] := Limit01(fShare[2] + 1 / ScreenSteps);
  fStatus := Language.Translate('LOADING_READY');
  RefreshProgress(true);
end;

procedure TScreenLoading.RefreshProgress(Force: boolean);
var
  Now: cardinal;
begin
  if (Display = nil) or (Display.CurrentScreen <> @ScreenLoading) then
    Exit;
  Now := SDL_GetTicks;
  if not Force and (fLastDraw <> 0) and (Now - fLastDraw < 33) then
    Exit;
  Display.Draw;
  Renderer.SwapBuffers;
  fLastDraw := Now;
end;

end.
