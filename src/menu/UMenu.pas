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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/menu/UMenu.pas $
 * $Id: UMenu.pas 3103 2014-11-22 23:21:19Z k-m_schindler $
 *}

unit UMenu;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UJoystick,
  UMusic;

type
  PMenu = ^TMenu;

  // what a screen shows, in words, see UAccessibility
  TSpoken = record
    Place: UTF8String; // the screen, or a question on it
    Part:  UTF8String; // a list or a step on it
    Focus: UTF8String; // what is selected
    Note:  UTF8String; // a short message
    More:  UTF8String; // only when somebody asks for it
  end;

  // what every screen can do
  TMenu = class
    public
      ShowFinish: boolean; // true if there is no fade

      constructor Create; virtual;

      procedure FadeTo(Screen: PMenu); overload;
      procedure FadeTo(Screen: PMenu; aSound: TSoundEffect); overload;

      function Draw: boolean; virtual; abstract;
      function ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; out SuppressKey: boolean): boolean; virtual;
      function ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean; virtual;
      // A controller button was pressed. Return false to use its default key (see PadDefaultKey).
      function ParseController(Pad: integer; Button: TPadButton; Repeated: boolean): boolean; virtual;
      function ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; virtual;
      procedure OnShow; virtual;
      procedure OnShowFinish; virtual;
      procedure OnHide; virtual;
      procedure OnWindowResized; virtual;
      procedure Describe(var S: TSpoken); virtual; // S is empty before
  end;

implementation

uses
  UDisplay;

constructor TMenu.Create;
begin
  inherited;
end;

procedure TMenu.FadeTo(Screen: PMenu);
begin
  Display.NextScreen := Screen;
end;

procedure TMenu.FadeTo(Screen: PMenu; aSound: TSoundEffect);
begin
  FadeTo(Screen);
  AudioPlayback.PlaySound(aSound);
end;

procedure TMenu.OnShow;
begin
end;

procedure TMenu.OnShowFinish;
begin
end;

procedure TMenu.OnHide;
begin
end;

procedure TMenu.OnWindowResized;
begin
end;

procedure TMenu.Describe(var S: TSpoken);
begin
end;

function TMenu.ShouldHandleInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean; out SuppressKey: boolean): boolean;
begin
  Result := true;
end;

function TMenu.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
begin
  Result := true;
end;

function TMenu.ParseController(Pad: integer; Button: TPadButton; Repeated: boolean): boolean;
begin
  Result := false;
end;

function TMenu.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
begin
  Result := true;
end;

end.
